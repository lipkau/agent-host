#!/usr/bin/env bash
# Remote commands are single-quoted on purpose: they expand in the container.
# shellcheck disable=SC2016
# Start the image with two workspace users and check logins, isolation and persistence.
#   tests/smoke.sh <image>
# Needs Docker, ssh and passwordless sudo (to clean up files owned by the test users).
set -euo pipefail

image=${1:?usage: tests/smoke.sh <image>}
name=agent-host-smoke
port=${SMOKE_PORT:-22222}
work=$(mktemp -d)
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; sudo rm -rf "$work"; }
trap cleanup EXIT

ssh-keygen -q -t ed25519 -N '' -f "$work/id"
mkdir -p "$work"/{home,host_keys,config,shared}
cp "$work/id.pub" "$work/config/authorized_keys"

start() {
  docker run -d --name "$name" --security-opt no-new-privileges:true -p "127.0.0.1:$port:22" \
    -e AGENT_USERS="alpha:2001 beta:2002" -e AGENT_SHARED_OWNER=alpha \
    -e AGENT_INSTALL_CLIS=0 -e PAPERLESS_URL=https://paperless.example \
    -v "$work/home:/home" -v "$work/host_keys:/etc/ssh/host_keys" \
    -v "$work/config:/config:ro" -v "$work/shared:/srv/shared" "$image" >/dev/null
  for _ in $(seq 1 60); do
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$name") == healthy ]] && return
    sleep 1
  done
  docker logs "$name"
  echo "container did not become healthy" >&2
  exit 1
}

as() {
  local user=$1; shift
  ssh -i "$work/id" -p "$port" -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile="$work/known_hosts" -o LogLevel=ERROR "$user@127.0.0.1" "$@"
}

failures=0
check() {
  local description=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok    $description"; else echo "FAIL  $description"; failures=$((failures + 1)); fi
}
fails() { ! "$@"; }

start
check "alpha logs in and is in the agents group" as alpha 'id | grep -q "(agents)"'
check "workspace AGENTS.md names the Paperless agent" as alpha 'grep -q "Paperless agent: alpha" ~/workspace/AGENTS.md'
check "workspace CLAUDE.md links to AGENTS.md" as alpha '[ "$(readlink ~/workspace/CLAUDE.md)" = AGENTS.md ]'
check "paperless skill is linked for Claude and Codex" as alpha 'test -f ~/.claude/skills/paperless/SKILL.md -a -f ~/.agents/skills/paperless/SKILL.md'
check "Paperless URL is configured" as alpha 'grep -qx https://paperless.example ~/.config/paperless/url'
check "t3code labels the environment with the workspace name" as alpha '[ "$(hostnamectl --pretty)" = alpha ]'
check "beta cannot read alpha's home" fails as beta 'ls /home/alpha'
check "alpha can write shared documents" as alpha 'echo hi > /srv/shared/note.txt'
check "beta can read shared documents" as beta 'grep -qx hi /srv/shared/note.txt'
check "beta cannot write shared documents" fails as beta 'touch /srv/shared/beta.txt'
check "root cannot log in" fails as root true
check "password logins are disabled" bash -c "docker exec $name sshd -T | grep -qx 'passwordauthentication no'"
check "local port forwarding is allowed" bash -c "docker exec $name sshd -T | grep -qx 'allowtcpforwarding local'"

fingerprint=$(ssh-keygen -lf "$work/host_keys/ssh_host_ed25519_key.pub")
as alpha 'echo kept > ~/workspace/marker'
docker rm -f "$name" >/dev/null
start
check "host key survives recreation" bash -c "[ \"\$(ssh-keygen -lf $work/host_keys/ssh_host_ed25519_key.pub)\" = '$fingerprint' ]"
check "home survives recreation" as alpha 'grep -qx kept ~/workspace/marker'

if ((failures > 0)); then
  docker logs "$name"
  echo "$failures check(s) failed" >&2
  exit 1
fi
echo "all checks passed"
