#!/usr/bin/env bash
# The fleet's LAST action on a ticket: push branch <KEY> once and open a DRAFT MR ({{GIT_HOST}}) / PR (GitHub).
# Nothing after this: no reviewers, no ready-for-review, no approvals, no merges, no further pushes.
#
# usage: fleet-publish.sh <worktree> <TICKET-KEY> <title> <body-file>
# prints: KEY=VALUE lines (STATUS=mr-opened|pr-opened, URL=..., BRANCH, BASE)
set -euo pipefail

wt="$1"; key="$2"; title="$3"; body_file="$4"
cd "$wt"
fail() { echo "ERROR=$*" >&2; exit 2; }

branch=$(git rev-parse --abbrev-ref HEAD)
[[ "$key" =~ ^[A-Z][A-Z0-9]+-[0-9]+$ ]] || fail "bad ticket key '$key'"
[ "$branch" = "$key" ] || fail "worktree is on '$branch', expected branch '$key'"

git fetch --quiet origin
base_ref=$(git symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null || echo refs/remotes/origin/master)
base="${base_ref#refs/remotes/origin/}"
[ "$branch" = "$base" ] && fail "branch equals base"

# Push once: if the branch is already on the remote, an MR/PR exists or someone else owns it.
git show-ref --verify --quiet "refs/remotes/origin/$branch" && fail "origin/$branch already exists — fleet never pushes twice"

# Fresh master: the branch must contain the latest origin/<base>.
git merge-base --is-ancestor "origin/$base" HEAD || fail "branch is behind fresh origin/$base — re-run fleet-worktree.sh to rebase"

ahead=$(git rev-list --count "origin/$base..HEAD")
[ "$ahead" -gt 0 ] || fail "no commits ahead of origin/$base"
[ -z "$(git status --porcelain)" ] || fail "uncommitted changes in worktree"

# No Claude signature anywhere in commits or the MR/PR text.
sig='co-authored-by:.*(claude|anthropic)|generated (with|by) .*claude|claude code|🤖|noreply@anthropic\.com'
git log --format=%B "origin/$base..HEAD" | grep -qiE "$sig" && fail "commit messages contain a Claude signature/trailer — amend them"
grep -qiE "$sig" "$body_file" && fail "MR body contains a Claude signature"
printf '%s' "$title" | grep -qiE "$sig|claude" && fail "MR title mentions Claude"

full_title="$key $title"
remote=$(git remote get-url origin)

if [[ "$remote" == *{{GIT_HOST}}* ]]; then
  glab auth status --hostname {{GIT_HOST}} >/dev/null 2>&1 || fail "glab not authenticated for {{GIT_HOST}}"
  git push --quiet -u origin "$branch"
  url=$(glab mr create --draft --yes \
          --source-branch "$branch" --target-branch "$base" \
          --title "$full_title" --description "$(cat "$body_file")" \
          --remove-source-branch 2>&1 | grep -Eo 'https://[^ ]+/merge_requests/[0-9]+' | head -1)
  echo "STATUS=mr-opened"; echo "URL=${url:-unknown}"
elif [[ "$remote" == *github.com* ]]; then
  gh auth status >/dev/null 2>&1 || fail "gh not authenticated"
  slug=$(printf '%s' "$remote" | sed -E 's#^(git@github.com:|https://github.com/)##; s#\.git$##')
  git push --quiet -u origin "$branch"
  url=$(gh pr create --repo "$slug" --draft --base "$base" --head "$branch" \
          --title "$full_title" --body-file "$body_file")
  echo "STATUS=pr-opened"; echo "URL=$url"
else
  fail "unknown remote $remote"
fi
echo "BRANCH=$branch"; echo "BASE=$base"
