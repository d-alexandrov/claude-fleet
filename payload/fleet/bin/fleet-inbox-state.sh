#!/usr/bin/env bash
# Inbox watermark + seen-ids.
#   fleet-inbox-state.sh get                    -> {"since": "...", "seen": [...]}
#   fleet-inbox-state.sh commit <until> <id>... -> advance watermark, remember ids (keeps last 500)
#   fleet-inbox-state.sh pending-add <file>     -> queue a digest held during quiet hours
#   fleet-inbox-state.sh pending-take           -> print + clear queued digests
set -euo pipefail
f="$HOME/.claude/fleet/inbox-state.json"
[ -f "$f" ] || jq -n --arg s "$(date -u -v-1d +%FT%TZ)" '{since:$s, seen:[], pending:[]}' > "$f"
cmd="${1:-get}"; shift || true
tmp=$(mktemp)
case "$cmd" in
  get) jq '{since, seen}' "$f" ;;
  commit)
    until="$1"; shift
    ids=$(printf '%s\n' "$@" | jq -R . | jq -s .)
    jq --arg u "$until" --argjson ids "$ids" '.since=$u | .seen=((.seen + $ids) | .[-500:])' "$f" > "$tmp" && mv "$tmp" "$f" ;;
  pending-add)
    jq --rawfile d "$1" '.pending += [$d]' "$f" > "$tmp" && mv "$tmp" "$f" ;;
  pending-take)
    jq -r '.pending | join("\n\n")' "$f"
    jq '.pending=[]' "$f" > "$tmp" && mv "$tmp" "$f" ;;
  *) echo "usage: get|commit|pending-add|pending-take" >&2; exit 2 ;;
esac
