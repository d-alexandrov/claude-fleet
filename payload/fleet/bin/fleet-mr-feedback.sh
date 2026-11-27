#!/usr/bin/env bash
# Token-free check for new MR/PR feedback on the fleet's published tickets (no LLM).
#
# usage: fleet-mr-feedback.sh            -> prints one JSON line per ticket that has NEW feedback; exit 0
#        fleet-mr-feedback.sh --quiet    -> no output; exit 0 if any ticket has new feedback, 1 if none
# Side effect: a ticket whose MR/PR is merged or closed gets ledger status done/closed and is no longer watched.
#
# Feedback = discussion notes / review comments / reviews, newer than the ledger's `feedback_seen`
# (ISO time), excluding the user's own and the fleet's own replies. Each note carries:
#   author, is_bot, body, path, line, resolvable, resolved, discussion (id), url, created_at
set -uo pipefail
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
F="$HOME/.claude/fleet"
state="$F/bin/fleet-state.sh"
# shellcheck source=/dev/null
[ -f "$F/identity.env" ] && source "$F/identity.env"
me_gl=$(glab api user 2>/dev/null | jq -r '.username // empty' || true)
me_gh=$(gh api user --jq .login 2>/dev/null || true)
# Automated reviewers that don't register as bots on the platform: config.yaml → mr_feedback.bots: [name, ...]
bots=$(sed -n 's/^[[:space:]]*bots:[[:space:]]*\[\(.*\)\].*/\1/p' "$F/config.yaml" | tr -d ' "'"'" | head -1)
quiet="${1:-}"
if [ "$quiet" = "--quiet" ]; then out=$("$0"); [ -n "$out" ]; exit $?; fi

"$state" list | jq -r '.tickets | to_entries[]
  | select(.value.status == "published" and (.value.mr_url // "") != "" and (.value.watch // "yes") != "no")
  | [.key, .value.mr_url, (.value.feedback_seen // "")] | @tsv' |
while IFS=$'\t' read -r key url seen; do
  # A stack publishes one MR for several tickets; watch it once, under the ticket that owns the branch.
  owner=$("$state" list | jq -r --arg u "$url" '[.tickets | to_entries[] | select(.value.mr_url == $u and .value.stack_final == "yes") | .key][0] // empty')
  [ -n "$owner" ] && [ "$owner" != "$key" ] && continue

  if [[ "$url" == *"/-/merge_requests/"* ]]; then
    host=$(sed -E 's#https?://([^/]+)/.*#\1#' <<<"$url")
    proj=$(sed -E 's#https?://[^/]+/(.*)/-/merge_requests/.*#\1#' <<<"$url" | jq -sRr '@uri' | sed 's/%0A$//')
    iid=$(sed -E 's#.*/merge_requests/([0-9]+).*#\1#' <<<"$url")
    mr=$(glab api --hostname "$host" "projects/$proj/merge_requests/$iid" 2>/dev/null) || continue
    st=$(jq -r .state <<<"$mr")
    notes=$(glab api --hostname "$host" --paginate "projects/$proj/merge_requests/$iid/discussions?per_page=100" 2>/dev/null |
      jq -s --arg me "$me_gl" --arg url "$url" --arg bots "$bots" '($bots | split(",")) as $b | [.[][] | .id as $d | .notes[]
        | select(.system | not) | select(.author.username != $me)
        | {author: .author.username, is_bot: ((.author.bot // false) or (.author.username | test("bot$|\\[bot\\]$"; "i")) or (.author.username as $a | $b | index($a) != null)),
           body, path: (.position.new_path // null), line: (.position.new_line // null),
           resolvable, resolved: (.resolved // false), discussion: $d, url: "\($url)#note_\(.id)", created_at}]')
  elif [[ "$url" == *"github.com"*"/pull/"* ]]; then
    repo=$(sed -E 's#https://github.com/([^/]+/[^/]+)/pull/.*#\1#' <<<"$url"); n=$(sed -E 's#.*/pull/([0-9]+).*#\1#' <<<"$url")
    pr=$(gh api "repos/$repo/pulls/$n" 2>/dev/null) || continue
    st=$(jq -r 'if .merged then "merged" else .state end' <<<"$pr")
    notes=$( { gh api --paginate "repos/$repo/pulls/$n/comments" 2>/dev/null | jq '[.[] | {author: .user.login, is_bot: (.user.type == "Bot"), body, path, line, resolvable: true, resolved: false, discussion: (.in_reply_to_id // .id | tostring), url: .html_url, created_at}]';
               gh api --paginate "repos/$repo/issues/$n/comments" 2>/dev/null | jq '[.[] | {author: .user.login, is_bot: (.user.type == "Bot"), body, path: null, line: null, resolvable: false, resolved: false, discussion: (.id | tostring), url: .html_url, created_at}]';
               gh api --paginate "repos/$repo/pulls/$n/reviews" 2>/dev/null | jq '[.[] | select(.body != "") | {author: .user.login, is_bot: (.user.type == "Bot"), body: "[review: \(.state)] \(.body)", path: null, line: null, resolvable: false, resolved: false, discussion: ("review-" + (.id | tostring)), url: .html_url, created_at: .submitted_at}]'; } |
      jq -s --arg me "$me_gh" --arg bots "$bots" '($bots | split(",")) as $b | add // [] | map(select(.author != $me) | .is_bot = (.is_bot or (.author as $a | $b | index($a) != null)))')
  else
    continue
  fi

  case "$st" in
    merged) "$state" set "$key" status done reason "MR merged" >/dev/null; continue ;;
    closed) "$state" set "$key" status closed reason "MR closed" >/dev/null; continue ;;
  esac
  new=$(jq -c --arg seen "$seen" '[.[] | select($seen == "" or .created_at > $seen) | select(.resolved | not)]' <<<"$notes")
  [ "$(jq length <<<"$new")" -gt 0 ] || continue
  jq -cn --arg key "$key" --arg url "$url" --argjson notes "$new" '{key: $key, mr_url: $url, new: $notes}'
done
