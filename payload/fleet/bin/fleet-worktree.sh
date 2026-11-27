#!/usr/bin/env bash
# Prepare an isolated worktree for one ticket on a branch named exactly after the ticket (e.g. PROJ-3444),
# always starting from a freshly pulled default branch (master/main).
#
# usage: fleet-worktree.sh <local-repo-name> <remote-url> <TICKET-KEY>
# prints: KEY=VALUE lines (WORKTREE, BRANCH, BASE, BASE_SHA, REPO, LOCAL_BASE)
# exit 4 = branch already exists outside the fleet (someone's own work) -> needs-human
# exit 5 = conflict while syncing an existing fleet worktree with fresh base -> needs-human
# exit 6 = stacked ticket whose parent branch doesn't exist locally yet -> wait for the parent
#
# Stacking: if the ledger has `stack_on <PARENT-KEY>`, the branch starts from the local branch <PARENT-KEY>
# (not origin/<base>) and an existing worktree is rebased onto that parent, so the stack stays linear.
# If the ledger also has `stack_final yes`, it is then rebased onto fresh origin/<base> (the whole stack
# goes into one MR from this branch). Prints STACK_ON when stacked.
set -euo pipefail

name="$1"; remote="$2"; key="$3"
projects="${FLEET_PROJECTS_ROOT:-$HOME/projects}"
wt_root="${FLEET_WORKTREES_ROOT:-$HOME/projects/.fleet-worktrees}"
repo="$projects/$name"
branch="$key"
wt="$wt_root/${name}-${key}"
stack_on=$("$HOME/.claude/fleet/bin/fleet-state.sh" get "$key" | jq -r '.stack_on // ""')
stack_final=$("$HOME/.claude/fleet/bin/fleet-state.sh" get "$key" | jq -r '.stack_final // ""')

[[ "$key" =~ ^[A-Z][A-Z0-9]+-[0-9]+$ ]] || { echo "ERROR=bad ticket key '$key'" >&2; exit 2; }

# Denylisted remotes are never worked on.
if grep -qF -- "$remote" <(sed -n '/^denylist:/,$p' "$HOME/.claude/fleet/repos.yaml"); then
  echo "ERROR=denylisted repo $remote" >&2; exit 3
fi

[ -e "$repo/.git" ] || git clone --quiet "$remote" "$repo"

# 1. Pull fresh base.
git -C "$repo" fetch --quiet --prune origin
base_ref=$(git -C "$repo" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null || true)
if [ -z "$base_ref" ]; then
  git -C "$repo" remote set-head origin --auto >/dev/null 2>&1 || true
  base_ref=$(git -C "$repo" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null || true)
fi
[ -z "$base_ref" ] && for b in master main; do
  git -C "$repo" show-ref --verify --quiet "refs/remotes/origin/$b" && base_ref="refs/remotes/origin/$b" && break
done
base="${base_ref#refs/remotes/origin/}"
base_sha=$(git -C "$repo" rev-parse "origin/$base")

# Also fast-forward your local master/main so the clone stays fresh — without ever touching your work:
# only when it's a pure fast-forward, and only via the ref if master isn't checked out, or a clean checkout if it is.
local_base="skipped"
co_path=$(git -C "$repo" worktree list --porcelain | awk -v b="refs/heads/$base" '/^worktree /{p=$2} $0=="branch "b{print p}')
if ! git -C "$repo" show-ref --verify --quiet "refs/heads/$base"; then
  local_base="absent"
elif [ -z "$co_path" ]; then
  git -C "$repo" fetch --quiet origin "$base:$base" 2>/dev/null && local_base="fast-forwarded" || local_base="diverged-left-alone"
elif [ -z "$(git -C "$co_path" status --porcelain)" ]; then
  git -C "$co_path" merge --quiet --ff-only "origin/$base" 2>/dev/null && local_base="fast-forwarded" || local_base="diverged-left-alone"
else
  local_base="checked-out-dirty-left-alone"
fi

# 2. Worktree on branch <KEY>.
mkdir -p "$wt_root"
start="origin/$base"
if [ -n "$stack_on" ]; then
  git -C "$repo" show-ref --verify --quiet "refs/heads/$stack_on" \
    || { echo "ERROR=stack parent branch $stack_on not found locally" >&2; exit 6; }
  start="$stack_on"
fi
if [ -d "$wt" ]; then
  # Our own worktree from an earlier round (never pushed — the fleet pushes once, at MR creation).
  if git -C "$wt" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    echo "ERROR=branch $branch already on remote; the fleet never updates a published branch" >&2; exit 4
  fi
  if ! git -C "$wt" rebase --quiet "$start" >/dev/null 2>&1; then
    git -C "$wt" rebase --abort >/dev/null 2>&1 || true
    echo "ERROR=conflict rebasing $branch onto $start" >&2; exit 5
  fi
elif git -C "$repo" show-ref --verify --quiet "refs/heads/$branch" \
  || git -C "$repo" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
  echo "ERROR=branch $branch already exists (local or remote) — likely your own work; not touching it" >&2; exit 4
else
  git -C "$repo" worktree add --quiet --no-track -b "$branch" "$wt" "$start"
fi
if [ -n "$stack_on" ] && [ "$stack_final" = "yes" ] \
   && ! git -C "$wt" merge-base --is-ancestor "origin/$base" HEAD; then
  if ! git -C "$wt" rebase --quiet "origin/$base" >/dev/null 2>&1; then
    git -C "$wt" rebase --abort >/dev/null 2>&1 || true
    echo "ERROR=conflict rebasing stack $branch onto fresh origin/$base" >&2; exit 5
  fi
fi

echo "WORKTREE=$wt"
echo "BRANCH=$branch"
echo "BASE=$base"
echo "BASE_SHA=$base_sha"
echo "REPO=$repo"
echo "LOCAL_BASE=$local_base"
[ -n "$stack_on" ] && echo "STACK_ON=$stack_on"
true
