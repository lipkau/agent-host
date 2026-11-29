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
echo "# global v1" >"$work/instructions/AGENTS.md"

# run_host <container> <port> <home> <workspaces> [docker run options]
run_host() {
  docker run -d --name "$1" --security-opt no-new-privileges:true -p "127.0.0.1:$2:22" "${@:5}" \
    -e AGENT_WORKSPACES="$4" -e AGENT_INSTALL_CLIS=0 -e PAPERLESS_URL=https://paperless.example \
    -v "$3:/home" -v "$work/host_keys:/etc/ssh/host_keys" \
    -v "$work/config:/config:ro" "$image" >/dev/null
  for _ in $(seq 1 60); do
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$1") == healthy ]] && return
    sleep 1
  done
  docker logs "$1"
  echo "container did not become healthy" >&2
  exit 1
}
start() { run_host "$name" "$port" "$work/home" "$1" -v "$work/instructions:/etc/agent-host/instructions:ro"; }

as() {
  local user=$1; shift
  ssh -i "$work/id" -p "${ssh_port:-$port}" -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile="$work/known_hosts" -o LogLevel=ERROR "$user@127.0.0.1" "$@"
}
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
check "coding tools run" as agent 'pwsh -NoProfile -Command "exit 0" && gh --version && git --version && ssh -V && c++ --version'
check "Playwright's Chromium launches as the agent" browser_launches
check "PowerShell telemetry is off in SSH sessions" as agent '[ "$POWERSHELL_TELEMETRY_OPTOUT" = 1 ]'
check "root cannot log in" fails as root true
check "password logins are disabled" bash -c "docker exec $name sshd -T | grep -qx 'passwordauthentication no'"
check "local port forwarding is allowed" bash -c "docker exec $name sshd -T | grep -qx 'allowtcpforwarding local'"
check "Claude Code and Codex read the mounted global instructions" \
  as agent 'for f in ~/.agents/AGENTS.md ~/.codex/AGENTS.md ~/.claude/CLAUDE.md; do grep -qx "# global v1" "$f" || exit 1; done'
# git pull replaces a changed file rather than rewriting it.
echo "# global v2" >"$work/instructions/AGENTS.md.new" && mv "$work/instructions/AGENTS.md.new" "$work/instructions/AGENTS.md"
check "a replaced instructions file reaches new sessions without a restart" as agent 'grep -qx "# global v2" ~/.claude/CLAUDE.md'

fingerprint=$(ssh-keygen -lf "$work/host_keys/ssh_host_ed25519_key.pub")
as agent 'echo kept > ~/workspaces/alpha/marker && echo "# edited" > ~/workspaces/beta/AGENTS.md && rm ~/.claude/CLAUDE.md && echo mine > ~/.claude/CLAUDE.md'
docker rm -f "$name" >/dev/null
start "alpha beta gamma"
check "host key survives recreation" bash -c "[ \"\$(ssh-keygen -lf $work/host_keys/ssh_host_ed25519_key.pub)\" = '$fingerprint' ]"
check "home survives recreation" as agent 'grep -qx kept ~/workspaces/alpha/marker'
check "an edited AGENTS.md is kept" as agent 'grep -qx "# edited" ~/workspaces/beta/AGENTS.md'
check "a new workspace is added on restart" as agent 'grep -qx "Paperless agent: gamma" ~/workspaces/gamma/AGENTS.md'
check "a file in place of the global instructions is linked again" as agent 'grep -qx "# global v2" ~/.claude/CLAUDE.md'
check "the file it replaced is moved aside" as agent 'grep -qx mine ~/.claude/CLAUDE.md.orig-*'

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
check "a host without the instructions mount gets no global instructions" on_second '[ ! -e ~/.agents/AGENTS.md ] && [ ! -L ~/.claude/CLAUDE.md ]'

if ((failures > 0)); then
  docker logs "$name"
  echo "$failures check(s) failed" >&2
  exit 1
fi
echo "all checks passed"
