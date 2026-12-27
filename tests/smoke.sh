#!/usr/bin/env bash
# Remote commands are single-quoted on purpose: they expand in the container.
# shellcheck disable=SC2016
# Start the image with two workspaces and check logins, provisioning and persistence.
#   tests/smoke.sh <image>
# Needs Docker, ssh and passwordless sudo (to clean up files owned by the agent user).
set -euo pipefail

image=${1:?usage: tests/smoke.sh <image>}
name=agent-host-smoke
second=$name-second
port=${SMOKE_PORT:-22222}
second_port=$((port + 1))
work=$(mktemp -d)
cleanup() { docker rm -f "$name" "$second" >/dev/null 2>&1 || true; sudo rm -rf "$work"; }
trap cleanup EXIT

ssh-keygen -q -t ed25519 -N '' -f "$work/id"
mkdir -p "$work"/{home,second-home,host_keys,config,instructions}
cp "$work/id.pub" "$work/config/authorized_keys"
# Quotes and a backslash check that Codex's TOML string keeps the file as it is.
printf '# host v1\nsay "hi" \\ there\n' >"$work/instructions/AGENTS.md"

# run_host <container> <port> <home> <workspaces> [docker run options]
run_host() {
  docker run -d --name "$1" --security-opt no-new-privileges:true -p "127.0.0.1:$2:22" "${@:5}" \
    -e AGENT_WORKSPACES="$4" -e AGENT_INSTALL_CLIS="${install_clis:-0}" -e PAPERLESS_URL=https://paperless.example \
    -v "$3:/home" -v "$work/host_keys:/etc/ssh/host_keys" \
    -v "$work/config:/config:ro" "$image" >/dev/null
  # The first start with AGENT_T3_SERVER=1 downloads t3code, so allow a few minutes.
  for _ in $(seq 1 300); do
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$1") == healthy ]] && return
    sleep 1
  done
  docker logs "$1"
  echo "container did not become healthy" >&2
  exit 1
}
start() {
  run_host "$name" "$port" "$work/home" "$1" -v "$work/instructions:/etc/agent-host/instructions:ro" -e AGENT_T3_SERVER=1 \
    -e AGENT_SYNC_INTERVAL=1 -e TZ=Asia/Tokyo
}

as() {
  local user=$1; shift
  ssh -i "$work/id" -p "${ssh_port:-$port}" -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile="$work/known_hosts" -o LogLevel=ERROR -o SendEnv=LC_ALL "$user@127.0.0.1" "$@"
}
as_german_client() { LC_ALL=de_DE.UTF-8 as agent "$@"; }
on_second() { ssh_port=$second_port as agent "$@"; }
second_presents_shared_key() {
  ssh-keyscan -t ed25519 -p "$second_port" 127.0.0.1 2>/dev/null |
    grep -qF "$(cut -d' ' -f2 "$work/host_keys/ssh_host_ed25519_key.pub")"
}

# Install a browser the way a repo would, then launch it through Playwright.
browser_launches() {
  as agent 'set -e; cd "$(mktemp -d)"
    npm install --silent --no-audit --no-fund playwright@1.65.1
    npx playwright install --only-shell chromium
    node -e "$(cat)"' <<'JS'
const { chromium } = require('playwright');
(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  await page.setContent('<h1>ok</h1>');
  if (await page.textContent('h1') !== 'ok' || (await page.screenshot()).length === 0) process.exit(1);
  await browser.close();
})().catch((error) => { console.error(error); process.exit(1); });
JS
}

# Docker's default seccomp profile blocks the namespaces Chromium's sandbox needs, hence --no-sandbox.
markdown_becomes_pdf() {
  as agent 'set -e; cd "$(mktemp -d)"
    printf "# Straße\n\nHello *PDF*\n" | pandoc --standalone --metadata title=Résumé -o page.html
    chromium-headless-shell --no-sandbox --no-pdf-header-footer --print-to-pdf=page.pdf page.html
    text=$(pdftotext page.pdf -)
    for word in Résumé Straße "Hello PDF"; do grep -qF "$word" <<<"$text"; done'
}

# Build a site with GitHub Pages' Jekyll; its gems include native extensions.
jekyll_builds() {
  as agent 'set -e; cd "$(mktemp -d)"
    printf "%s\n" "source \"https://rubygems.org\"" "gem \"jekyll\", \"3.10.0\"" >Gemfile
    printf "%s\n" --- --- "<p>{{ 1 | plus: 1 }}</p>" >index.html
    bundle install --quiet && bundle exec jekyll build --quiet
    grep -qx "<p>2</p>" _site/index.html && [ -d ~/.local/share/gem/gems ]'
}

# The hook adds a line per run and fails; with AGENT_SYNC_INTERVAL=1 more runs follow within seconds.
sync_hook_repeats() {
  as agent 'rm -f ~/sync-runs
    for _ in $(seq 1 15); do
      [ "$(grep -cx "2000 /home/agent" ~/sync-runs 2>/dev/null)" -ge 2 ] && exit 0
      sleep 1
    done
    exit 1'
}

# A t3code app probes the same URL.
t3_server_ready() {
  as agent 'for _ in $(seq 1 300); do curl -fsS -o /dev/null --max-time 5 http://127.0.0.1:3773/ && exit; sleep 1; done; exit 1'
}
t3_server='pid=$(jq -r .pid ~/.t3/userdata/server-runtime.json)'
health_check() { docker exec "$name" sh -c "$(docker inspect -f '{{index .Config.Healthcheck.Test 1}}' "$name")"; }

failures=0
check() {
  local description=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok    $description"; else echo "FAIL  $description"; failures=$((failures + 1)); fi
}
fails() { ! "$@"; }

start "alpha beta"
check "agent logs in with uid 2000" as agent '[ "$(id -u)" = 2000 ]'
check "home is private to the agent" as agent '[ "$(stat -c %a ~)" = 700 ]'
check "each workspace's AGENTS.md names its Paperless agent" \
  as agent 'grep -qx "Paperless agent: alpha" ~/workspaces/alpha/AGENTS.md && grep -qx "Paperless agent: beta" ~/workspaces/beta/AGENTS.md'
check "workspace CLAUDE.md links to AGENTS.md" as agent '[ "$(readlink ~/workspaces/alpha/CLAUDE.md)" = AGENTS.md ]'
check "paperless skill is linked for Claude and Codex" as agent 'test -f ~/.claude/skills/paperless/SKILL.md -a -f ~/.agents/skills/paperless/SKILL.md'
check "Paperless URL is configured" as agent 'grep -qx https://paperless.example ~/.config/paperless/url'
check "paperless skill uses the token of the workspace it runs in" \
  as agent 'mkdir -p ~/workspaces/beta/sub && cd ~/workspaces/beta/sub && ~/.claude/skills/paperless/paperless.sh meta 2>&1 | grep -q "agent-beta.token"'
check "paperless skill refuses to run outside a workspace" \
  as agent 'cd /tmp && ~/.claude/skills/paperless/paperless.sh meta 2>&1 | grep -q "no AGENTS.md"'
check "coding tools run" as agent 'pwsh -NoProfile -Command "exit 0" && gh --version && git --version && ssh -V && c++ --version && python3 -c "import yaml"'
check "build tools run" as agent 'make --version && shellcheck --version && go version && echo "package p" | gofmt && deno --version'
check "file inspection tools run" as agent '[ "$(echo %PDF-1.7 | file -b --mime-type -)" = application/pdf ] &&
  [ "$(printf A | xxd -p)" = 41 ] && [ "$(printf "a b\nccc d\n" | column -t | head -n 1)" = "a    b" ]'
check "ss shows listening ports" as agent 'ss -Htln "sport = :22" | grep -q LISTEN'
check "fuser finds the processes using a file" as agent 'f=$(mktemp) && exec 3<"$f" && fuser "$f" 2>/dev/null | grep -qw "$$"'
check "Python creates virtual environments with pip" as agent 'v=$(mktemp -d) && python3 -m venv "$v" && "$v/bin/pip" --version'
check "Ruby is 3.3, the series GitHub Pages runs" as agent 'ruby -e "exit RUBY_VERSION.start_with?(%q(3.3.))"'
check "libGL loads, for OpenCascade CAD wheels" as agent 'python3 -c "import ctypes; ctypes.CDLL(\"libGL.so.1\")"'
check "Jekyll builds a site with gems installed into the home" jekyll_builds
check "Playwright's Chromium launches as the agent" browser_launches
check "Pandoc and Chromium turn Markdown into a PDF" markdown_becomes_pdf
check "PowerShell telemetry is off in SSH sessions" as agent '[ "$POWERSHELL_TELEMETRY_OPTOUT" = 1 ]'
check "SSH sessions use the container's time zone" as agent '[ "$(date +%z)" = +0900 ]'
check "SSH sessions use UTF-8" as agent '[ "$(locale charmap)" = UTF-8 ]'
check "SSH sessions use UTF-8 when the client sends a locale the image lacks" as_german_client '[ "$(locale charmap)" = UTF-8 ]'
check "the t3code server answers on loopback" t3_server_ready
check "the t3code server is not reachable from the network" \
  fails as agent 'curl -fsS -o /dev/null --max-time 5 "http://$(hostname -i | cut -d" " -f1):3773/"'
check "t3's service launcher runs the t3code server, so it can update itself" \
  as agent "$t3_server"' && grep -q __service-launcher "/proc/$(ps -o ppid= -p "$pid" | tr -d " ")/cmdline"'
check "agent sessions get the SSH session's environment" as agent "$t3_server"' && env=$(tr "\0" "\n" <"/proc/$pid/environ")
  for v in GEM_HOME LANG LC_ALL POWERSHELL_TELEMETRY_OPTOUT; do grep -qxF "$v=$(printenv $v)" <<<"$env" || exit 1; done
  grep -q "^PATH=$HOME/.local/bin:" <<<"$env"'
# Bash starts background commands, such as sshd, with SIGINT and SIGQUIT ignored.
check "Ctrl-C works in SSH sessions" as agent '[ $((0x$(sed -n "s/^SigIgn:[[:space:]]*//p" /proc/self/status) & 6)) = 0 ]'
check "root cannot log in" fails as root true
check "password logins are disabled" bash -c "docker exec $name sshd -T | grep -qx 'passwordauthentication no'"
check "local port forwarding is allowed" bash -c "docker exec $name sshd -T | grep -qx 'allowtcpforwarding local'"
codex_instructions='python3 -c "import tomllib; print(tomllib.load(open(\"/etc/codex/config.toml\", \"rb\"))[\"developer_instructions\"], end=\"\")"'
check "Claude Code reads the host instructions" as agent 'cmp /etc/claude-code/CLAUDE.md /etc/agent-host/instructions/AGENTS.md'
check "Codex reads the host instructions" as agent "[ \"\$($codex_instructions)\" = \"\$(cat /etc/agent-host/instructions/AGENTS.md)\" ]"
check "the agent cannot change Codex's host instructions" fails as agent 'echo x >>/etc/codex/config.toml'
check "the user's own global instructions are left alone" as agent '[ ! -e ~/.agents/AGENTS.md ] && [ ! -e ~/.claude/CLAUDE.md ] && [ ! -e ~/.codex/AGENTS.md ]'
# git pull replaces a changed file rather than rewriting it.
echo "# host v2" >"$work/instructions/AGENTS.md.new" && mv "$work/instructions/AGENTS.md.new" "$work/instructions/AGENTS.md"
check "a replaced instructions file reaches Claude Code without a restart" as agent 'grep -qx "# host v2" /etc/claude-code/CLAUDE.md'

fingerprint=$(ssh-keygen -lf "$work/host_keys/ssh_host_ed25519_key.pub")
as agent 'echo kept > ~/workspaces/alpha/marker && echo "# edited" > ~/workspaces/beta/AGENTS.md && echo mine > ~/.claude/CLAUDE.md
  rm ~/.claude/skills/paperless && mkdir ~/.claude/skills/paperless && echo mine > ~/.claude/skills/paperless/SKILL.md
  mkdir -p ~/.config/agent-host && printf "#!/bin/sh\necho \"\$(id -u) \$HOME\" >>~/sync-runs\nexit 3\n" >~/.config/agent-host/sync
  chmod +x ~/.config/agent-host/sync'
check "the health check passes while the t3code server answers" health_check
as agent "$t3_server"' && kill -STOP "$pid"'
check "the health check fails when the t3code server hangs" fails health_check
docker rm -f "$name" >/dev/null
start "alpha beta gamma"
check "host key survives recreation" bash -c "[ \"\$(ssh-keygen -lf $work/host_keys/ssh_host_ed25519_key.pub)\" = '$fingerprint' ]"
check "home survives recreation" as agent 'grep -qx kept ~/workspaces/alpha/marker'
check "an edited AGENTS.md is kept" as agent 'grep -qx "# edited" ~/workspaces/beta/AGENTS.md'
check "a new workspace is added on restart" as agent 'grep -qx "Paperless agent: gamma" ~/workspaces/gamma/AGENTS.md'
check "a replaced instructions file reaches Codex after a restart" as agent "[ \"\$($codex_instructions)\" = '# host v2' ]"
check "the user's own CLAUDE.md is kept" as agent 'grep -qx mine ~/.claude/CLAUDE.md'
check "the user's own skill folder is kept" \
  as agent 'grep -qx mine ~/.claude/skills/paperless/SKILL.md && [ ! -e ~/.claude/skills/paperless/paperless ]'
check "the sync hook runs as the agent, again after it fails" sync_hook_repeats
check "the t3code server starts again on recreation" t3_server_ready
check "the t3code server reuses the runtime in the home" fails bash -c "docker logs $name 2>&1 | grep -q 'installing t3code'"

as agent 'printf "%s\n" "#!/bin/sh" "trap \"touch ~/hook-stopped; exit\" TERM" "touch ~/hook-running" "sleep 60 & wait" >~/.config/agent-host/sync
  for _ in $(seq 1 15); do [ -e ~/hook-running ] && exit; sleep 1; done; exit 1'
docker stop "$name" >/dev/null
check "the container stops before Docker kills it" bash -c "[ \"\$(docker inspect -f '{{.State.ExitCode}}' $name)\" = 0 ]"
check "stopping lets the t3code server shut down" fails sudo test -e "$work/home/agent/.t3/userdata/server-runtime.json"
check "stopping lets a running sync hook clean up" sudo test -e "$work/home/agent/hook-stopped"

docker rm -f "$name" >/dev/null
start ""
check "starts without workspaces" as agent true
check "a removed workspace keeps its folder" as agent 'grep -qx kept ~/workspaces/alpha/marker'

# docker.config's coding host reuses the document host's SSH keys and authorized_keys.
run_host "$second" "$second_port" "$work/second-home" ""
check "a second host presents the shared host key" second_presents_shared_key
check "a second host accepts the shared login keys" on_second true
check "the first host keeps working beside it" as agent true
check "a second host has its own home" on_second '[ ! -e ~/workspaces/alpha/marker ]'
check "a host without the instructions mount gets no host instructions" on_second '[ ! -e /etc/claude-code/CLAUDE.md ] && [ ! -e /etc/codex/config.toml ]'
# The bracket keeps pgrep from matching the shell that runs it.
check "a host without AGENT_T3_SERVER starts no t3code server" on_second '! pgrep -f "[_]_service-launcher" && [ ! -e ~/.t3 ]'
check "a home without a sync hook runs none" fails bash -c "docker logs $second 2>&1 | grep -q 'sync: running'"

# Stand-ins in the home come first in PATH: npm hangs, and the first download fails.
on_second 'cat >~/.local/bin/npm && chmod +x ~/.local/bin/npm' <<'SH'
#!/bin/sh
touch ~/npm-running
exec sleep 600
SH
on_second 'cat >~/.local/bin/curl && chmod +x ~/.local/bin/curl' <<'SH'
#!/bin/sh
[ -e ~/download-failed ] || { touch ~/download-failed; exit 22; }
pwd >~/install-directory
echo 'printf "#!/bin/sh\n" >~/.local/bin/claude && chmod +x ~/.local/bin/claude'
SH
docker rm -f "$second" >/dev/null
install_clis=1 run_host "$second" "$second_port" "$work/second-home" ""
check "logins work while a CLI install hangs" on_second '[ -e ~/npm-running ] && [ ! -e ~/.local/bin/codex ]'
check "a failed CLI install is tried again, without waiting for the other" \
  on_second 'for _ in $(seq 1 90); do [ -x ~/.local/bin/claude ] && exit; sleep 1; done; exit 1'
check "the CLI installs do not run in /" on_second '[ "$(cat ~/install-directory)" = ~ ]'

if ((failures > 0)); then
  docker logs "$name"
  sudo tail -n 50 "$work/home/agent/.t3/userdata/logs/boot-service.log" || true
  echo "$failures check(s) failed" >&2
  exit 1
fi
echo "all checks passed"
