#!/usr/bin/env bash
# Run the paperless skill's script against a stub of the Paperless API on localhost.
# Needs curl, jq and python3; no Docker, and never a real server or token.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script=$root/skills/paperless/paperless.sh
work=$(mktemp -d)
python3 "$root/tests/paperless-stub.py" "$work/port" &
stub=$!
trap 'kill "$stub" 2>/dev/null || true; rm -rf "$work"' EXIT
for _ in $(seq 1 100); do [[ -f $work/port ]] && break; sleep 0.1; done
[[ -f $work/port ]] || { echo "the stub server did not start" >&2; exit 1; }

export XDG_CONFIG_HOME=$work/config TMPDIR=$work/tmp no_proxy=127.0.0.1
mkdir -p "$XDG_CONFIG_HOME/paperless" "$TMPDIR" "$work/workspace"
echo "http://127.0.0.1:$(<"$work/port")/" >"$XDG_CONFIG_HOME/paperless/url"
echo stub-token >"$XDG_CONFIG_HOME/paperless/agent-health.token"
echo wrong-token >"$XDG_CONFIG_HOME/paperless/agent-revoked.token"
echo "Paperless agent: health" >"$work/workspace/AGENTS.md"
cd "$work/workspace"

failed=0
# expect <description> <exit status, or "fails"> <text the output must contain> <paperless.sh arguments>
expect() {
  local description=$1 want=$2 text=$3 output status=0
  output=$("$script" "${@:4}" 2>&1) || status=$?
  [[ $want == fails && $status -ne 0 ]] && want=$status
  if [[ $status == "$want" && $output == *"$text"* && $output != *-token* ]]; then
    echo "ok: $description"
  else
    printf 'FAIL: %s (exit status %s)\n%s\n' "$description" "$status" "$output"
    failed=1
  fi
}

expect "list shows names instead of ids, and leaves out tags the agent can't see" 0 \
  $'1\t2026-03-04\tBescheid\\tMärz\tKrankenkasse\t\tagent:health' list --from 2026-01-01 Haushaltshilfe
expect "list says when nothing matches" 0 "0 document(s)" list nothing
expect "meta lists the names to filter by" 0 $'Krankenkasse\t2' meta
expect "show prints notes and OCR text" 0 $'- Frist beachten\n\n--- content (OCR text) ---\nHaushaltshilfe' show 1

expect "a rejected query says what is wrong with it" fails "Invalid date value 'gestern'" list created:gestern
expect "--similar with a query says they can't be combined" fails "Specify only one of" list --similar 1 Rechnung
expect "a reason that isn't JSON is shown too" fails "Invalid more_like_id" list --similar 404
for id in 404 500; do
  # The last line keeps $() from cutting off blank ones.
  output=$("$script" list --similar "$id" 2>&1 || true; echo end)
  if grep -qE '^(Paperless: *)?$' <<<"$output"; then
    printf 'FAIL: list --similar %s printed a blank line or reason\n%s\n' "$id" "$output"
    failed=1
  else
    echo "ok: list --similar $id prints no blank line or reason"
  fi
done
expect "show names a missing document as the problem" fails "No Document matches" show 404
expect "file names a missing document as the problem" fails "No Document matches" file 404
expect "a download that breaks off fails" fails "curl:" file 2
echo "Paperless agent: revoked" >AGENTS.md
expect "a rejected token is named as the problem" fails "Invalid token." list
echo "Paperless agent: health" >AGENTS.md

if [[ -z $(ls -A "$TMPDIR") ]]; then
  echo "ok: failed downloads leave nothing behind"
else
  echo "FAIL: failed downloads left files behind:"; find "$TMPDIR" -mindepth 1
  failed=1
fi

path=$("$script" file 1)
if [[ $path == "$TMPDIR"/paperless.*/"Bescheid #1 (März).pdf" ]] &&
  printf '%%PDF-1.7\n\0\377 scan\n' | cmp - "$path"; then
  echo "ok: file saves the original under its own name inside the temp dir"
else
  echo "FAIL: file printed $path"
  failed=1
fi

exit "$failed"
