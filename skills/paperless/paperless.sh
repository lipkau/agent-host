#!/usr/bin/env bash
# Read-only access to Paperless-ngx documents shared with this workspace's agent.
#   paperless.sh list [filters] [query]  documents the agent can see, newest first
#       --from YYYY-MM-DD  --to YYYY-MM-DD   created date range (inclusive)
#       --correspondent NAME  --type NAME     exact name, case-insensitive
#       --similar ID                          documents similar to ID, closest first; not with a query
#       query                                 full text, see SKILL.md for syntax
#   paperless.sh meta                    correspondents and types in use
#   paperless.sh show <id>               metadata, notes and OCR text
#   paperless.sh file <id>               original file in a temp dir, prints its path
# The agent comes from the "Paperless agent: <name>" line in the nearest AGENTS.md at or
# above the current directory. Its token is read from ~/.config/paperless/agent-<name>.token;
# the server from ~/.config/paperless/url.
set -euo pipefail

usage() { sed -n '2,15s/^# \{0,1\}//p' "$0" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
cmd=$1; shift

# Walk up to the first AGENTS.md that names a Paperless agent.
agent=
dir=$PWD
while :; do
  if [[ -f $dir/AGENTS.md ]]; then
    agent=$(sed -n 's/^Paperless agent: *\([a-z0-9-]*\) *$/\1/p' "$dir/AGENTS.md" | head -n 1)
    [[ -n $agent ]] && break
  fi
  [[ $dir == / ]] && break
  dir=$(dirname "$dir")
done
[[ -n $agent ]] || { echo "no AGENTS.md at or above $PWD names a Paperless agent (\"Paperless agent: <name>\")" >&2; exit 1; }

conf=${XDG_CONFIG_HOME:-$HOME/.config}/paperless
token_file=$conf/agent-$agent.token
[[ -r $token_file ]] || { echo "no token for Paperless agent '$agent' at $token_file" >&2; exit 1; }
base=$(cat "$conf/url" 2>/dev/null) || { echo "missing $conf/url (the Paperless server address)" >&2; exit 1; }
base=${base%/}/api

# The token goes in through a file descriptor, so it never shows up in `ps`.
request() {
  curl -sS -m 60 -H @<(printf 'Authorization: Token %s\n' "$(<"$token_file")") \
    -H 'Accept: application/json; version=10' "$@"
}

# For a request the server rejects (exit status 22), curl reports only the HTTP status; the
# reason, such as an invalid date in a query, is in the body.
api() {
  local body status=0
  body=$(request --fail-with-body "$@") || status=$?
  if [[ $status -eq 22 ]]; then
    jq -Rrs '[fromjson? // . | .. | strings | select(test("\\S"))][:5][] | "Paperless: \(.[:300] | rtrimstr("\n"))"' <<<"$body" >&2
  fi
  [[ $status -eq 0 ]] || return "$status"
  printf '%s\n' "$body"
}

# Resolve id -> name maps for the objects this agent may see.
names() { api "$base/$1/?page_size=1000&fields=id,name" | jq 'reduce .results[] as $o ({}; .[$o.id|tostring] = $o.name)'; }

case $cmd in
  list)
    # shellcheck disable=SC2054  # the commas belong to the fields value
    args=(-G --data-urlencode page_size=1000 --data-urlencode ordering=-created
      --data-urlencode fields=id,title,created,correspondent,document_type,tags)
    query=()
    while [[ $# -gt 0 ]]; do
      case $1 in
        --from) args+=(--data-urlencode "created__date__gte=$2"); shift 2 ;;
        --to) args+=(--data-urlencode "created__date__lte=$2"); shift 2 ;;
        --correspondent) args+=(--data-urlencode "correspondent__name__iexact=$2"); shift 2 ;;
        --type) args+=(--data-urlencode "document_type__name__iexact=$2"); shift 2 ;;
        --similar) args+=(--data-urlencode "more_like_id=$2"); shift 2 ;;
        --*) usage ;;
        *) query+=("$1"); shift ;;
      esac
    done
    [[ ${#query[@]} -gt 0 ]] && args+=(--data-urlencode "query=${query[*]}")
    tags=$(names tags)
    corr=$(names correspondents)
    types=$(names document_types)
    api "${args[@]}" "$base/documents/" |
      jq -r --argjson t "$tags" --argjson c "$corr" --argjson d "$types" '
        "\(.count) document(s)",
        (.results[] | [ .id, .created[:10], .title,
          ($c[.correspondent|tostring] // ""), ($d[.document_type|tostring] // ""),
          ([.tags[] | $t[tostring] // empty] | join(", ")) ] | @tsv)'
    ;;
  meta)
    for kind in correspondents document_types; do
      echo "== $kind (name, documents)"
      api "$base/$kind/?page_size=1000&ordering=name&fields=name,document_count" |
        jq -r '.results[] | select(.document_count > 0) | [.name, .document_count] | @tsv'
    done
    ;;
  show)
    [[ ${1:-} =~ ^[0-9]+$ ]] || usage
    tags=$(names tags)
    corr=$(names correspondents)
    types=$(names document_types)
    api "$base/documents/$1/" |
      jq -r --argjson t "$tags" --argjson c "$corr" --argjson d "$types" '
        "id: \(.id)", "title: \(.title)", "created: \(.created)",
        "correspondent: \($c[.correspondent|tostring] // "")",
        "document type: \($d[.document_type|tostring] // "")",
        "tags: \([.tags[] | $t[tostring] // empty] | join(", "))",
        "file: \(.original_file_name // "")",
        (if (.notes|length) > 0 then "notes:", (.notes[] | "- \(.note)") else empty end),
        "", "--- content (OCR text) ---", .content'
    ;;
  file)
    [[ ${1:-} =~ ^[0-9]+$ ]] || usage
    name=$(api "$base/documents/$1/?fields=original_file_name" | jq -r '.original_file_name // "document"')
    dir=$(mktemp -d "${TMPDIR:-/tmp}/paperless.XXXXXX")
    trap 'rm -rf "$dir"' EXIT # don't leave part of a private document behind
    request -f -o "$dir/${name##*/}" "$base/documents/$1/download/?original=true"
    trap - EXIT
    echo "$dir/${name##*/}"
    ;;
  *) usage ;;
esac
