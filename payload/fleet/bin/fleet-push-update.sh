#!/usr/bin/env bash
# Push follow-up commits (MR feedback fixes) to the fleet's OWN already-published branch.
# The only push after fleet-publish.sh, and only from the MR feedback loop.
#
# usage: fleet-push-update.sh <worktree> <TICKET-KEY>
# Refuses: tickets not published by the fleet, wrong branch, anything that isn't a fast-forward of the remote
# branch (never force), dirty trees, AI signatures, protected paths. prints: PUSHED=<old>..<new>
set -euo pipefail
wt="$1"; key="$2"
fail() { echo "ERROR=$*" >&2; exit 2; }
cd "$wt"

entry=$("$HOME/.claude/fleet/bin/fleet-state.sh" get "$key")
[ "$(jq -r .status <<<"$entry")" = published ] || fail "$key is not a published fleet ticket"
[ -n "$(jq -r '.mr_url // empty' <<<"$entry")" ] || fail "$key has no mr_url"
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" = "$key" ] || fail "worktree is on '$branch', expected '$key'"
[ -z "$(git status --porcelain)" ] || fail "uncommitted changes"

git fetch --quiet origin "$branch"
git merge-base --is-ancestor "origin/$branch" HEAD || fail "HEAD is not a fast-forward of origin/$branch (someone else pushed?); never force-pushing"
new=$(git rev-list --count "origin/$branch..HEAD")
[ "$new" -gt 0 ] || fail "nothing new to push"

sig='co-authored-by:.*(claude|anthropic)|generated (with|by) .*claude|claude code|🤖|noreply@anthropic\.com'
git log --format=%B "origin/$branch..HEAD" | grep -qiE "$sig" && fail "new commits contain an AI signature"
git diff --name-only "origin/$branch..HEAD" | grep -qiE '(^|/)(environments/prod|secrets?)(/|$)|(^|/)\.env|terraform|\.tfvars$|sealed' \
  && fail "feedback fix touches a protected path"

old=$(git rev-parse --short "origin/$branch")
git push --quiet origin "HEAD:refs/heads/$branch"
echo "PUSHED=$old..$(git rev-parse --short HEAD)"
