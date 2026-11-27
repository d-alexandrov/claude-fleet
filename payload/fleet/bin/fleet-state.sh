#!/usr/bin/env bash
# Tiny ledger so runs are idempotent.
#   fleet-state.sh get <KEY>                      -> JSON for the ticket (or {})
#   fleet-state.sh set <KEY> <field> <value> ...  -> sets fields, stamps updated_at
#   fleet-state.sh list                           -> whole ledger
set -euo pipefail
state="${FLEET_STATE:-$HOME/.claude/fleet/state.json}"
[ -f "$state" ] || echo '{"tickets":{}}' > "$state"
cmd="$1"; shift || true
case "$cmd" in
  get)  jq --arg k "$1" '.tickets[$k] // {}' "$state" ;;
  list) jq . "$state" ;;
  set)
    key="$1"; shift
    tmp=$(mktemp)
    args=(--arg k "$key" --arg now "$(date -u +%FT%TZ)")
    filter='.tickets[$k] = ((.tickets[$k] // {}) + {updated_at: $now}'
    i=0
    while [ $# -ge 2 ]; do
      args+=(--arg "f$i" "$1" --arg "v$i" "$2")
      filter+=" + {(\$f$i): \$v$i}"
      shift 2; i=$((i+1))
    done
    filter+=')'
    jq "${args[@]}" "$filter" "$state" > "$tmp" && mv "$tmp" "$state"
    ;;
  *) echo "usage: fleet-state.sh get|set|list" >&2; exit 2 ;;
esac
