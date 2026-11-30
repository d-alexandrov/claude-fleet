#!/usr/bin/env bash
# Install (or update) the Claude fleet from this repo's payload/ into ~/.claude.
#
# usage: install.sh [--force]
#   Creates ~/.claude/fleet/identity.env with your ids and hosts. On first run it asks for them. Any value can
#   instead come from an environment variable of the same name (e.g. GIT_HOST=gitlab.example.com ./install.sh).
#   Also creates config.yaml, repos.yaml and schedule.env from templates, plus the runs/, memory/ and handoffs/ dirs.
#   Never overwrites your config, repo map, schedule, ledger or logs. --force refreshes scripts, skills and agents
#   (that's how you update).
#   Starts nothing: run `~/.claude/fleet/bin/fleetctl start` when you're ready.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
payload="$here/payload"
dest="$HOME/.claude"
id="$dest/fleet/identity.env"
force="${1:-}"

KEYS=(USER_NAME SLACK_USER_ID SLACK_SELF_DM_CHANNEL SLACK_HANDLE JIRA_ACCOUNT_ID JIRA_SITE GIT_HOST)
prompt_for() {
  case "$1" in
    USER_NAME)             echo "Your full name" ;;
    SLACK_USER_ID)         echo "Slack member id (profile → ⋮ → Copy member ID, starts with U)" ;;
    SLACK_SELF_DM_CHANNEL) echo "Slack self-DM channel id (DM with yourself → name → About, starts with D)" ;;
    SLACK_HANDLE)          echo "Slack handle, without @" ;;
    JIRA_ACCOUNT_ID)       echo "Jira accountId (your Jira profile URL, after /people/)" ;;
    JIRA_SITE)             echo "Jira site (e.g. yourcompany.atlassian.net)" ;;
    GIT_HOST)              echo "Main git host for MRs/PRs (e.g. gitlab.example.com or github.com)" ;;
  esac
}

missing_tools=()
for t in jq git python3; do command -v "$t" >/dev/null || missing_tools+=("$t"); done
command -v claude >/dev/null || command -v codex >/dev/null || missing_tools+=(claude-or-codex)
[ ${#missing_tools[@]} -eq 0 ] || { echo "missing required tools: ${missing_tools[*]}" >&2; exit 1; }
command -v glab >/dev/null || echo "note: glab not found (needed for GitLab MRs: brew install glab)"
command -v gh   >/dev/null || echo "note: gh not found (needed for GitHub PRs: brew install gh)"

mkdir -p "$dest/fleet/bin" "$dest/fleet/runs" "$dest/fleet/memory" "$dest/fleet/handoffs" "$dest/fleet/pids" \
         "$dest/skills" "$dest/agents"

# identity.env: what exists wins; gaps come from same-named env vars, then from prompts. (bash 3.2-safe)
for k in "${KEYS[@]}"; do printf -v "ENV_$k" '%s' "${!k:-}"; unset "$k"; done
if [ -f "$id" ]; then
  # shellcheck source=/dev/null
  source "$id"
fi
changed=0
for k in "${KEYS[@]}"; do
  [ -n "${!k:-}" ] && continue
  e="ENV_$k"
  if [ -n "${!e:-}" ]; then printf -v "$k" '%s' "${!e}"
  elif [ -t 0 ]; then read -rp "  $(prompt_for "$k"): " "$k"
  fi
  [ -n "${!k:-}" ] || { echo "missing value: $k ($(prompt_for "$k")); set it as an env var or run interactively" >&2; exit 1; }
  changed=1
done
if [ $changed = 1 ] || [ ! -f "$id" ]; then
  ( umask 077
    { echo "# Your fleet identity. Personal: keep it out of anything you share (pack.py scrubs these values)."
      for k in "${KEYS[@]}"; do printf '%s="%s"\n' "$k" "${!k}"; done; } > "$id" )
  chmod 600 "$id"
  echo "wrote $id"
fi
for k in "${KEYS[@]}"; do export "${k?}"; done

render() { # payload file -> destination, {{PLACEHOLDERS}} filled from identity.env
  python3 - "$1" "$2" <<'PY'
import os, re, sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
s = re.sub(r"\{\{([A-Z_]+)\}\}", lambda m: os.environ.get(m.group(1), m.group(0)), s)
left = sorted(set(re.findall(r"\{\{[A-Z_]+\}\}", s)))
if left:
    sys.exit(f"unfilled placeholders in {src}: {left}")
os.makedirs(os.path.dirname(dst), exist_ok=True)
open(dst, "w").write(s)
PY
  if [ -x "$1" ]; then chmod +x "$2"; fi
}

installed=(); kept=()
while IFS= read -r -d '' f; do
  rel="${f#"$payload"/}"
  case "$rel" in
    fleet/config.example.yaml) target="$dest/fleet/config.yaml" ;;
    fleet/repos.example.yaml)  target="$dest/fleet/repos.yaml" ;;
    *)                         target="$dest/$rel" ;;
  esac
  user_owned=0
  case "$rel" in fleet/config.example.yaml|fleet/repos.example.yaml|fleet/schedule.env) user_owned=1 ;; esac
  if [ -e "$target" ] && { [ $user_owned = 1 ] || [ "$force" != "--force" ]; }; then
    kept+=("${target#"$dest"/}"); continue
  fi
  render "$f" "$target"; installed+=("${target#"$dest"/}")
done < <(find "$payload" -type f -print0)

[ -f "$dest/fleet/state.json" ] || echo '{"tickets":{}}' > "$dest/fleet/state.json"

for role in fleet-engineer fleet-reviewer; do
  target="$dest/agents/$role-strong.md"
  if [ ! -e "$target" ] || [ "$force" = "--force" ]; then
    sed -e "s/^name: $role$/name: $role-strong/" -e 's/^model: sonnet$/model: opus/' -e 's/^description: /description: Use only after ticket-scoped model approval. /' "$dest/agents/$role.md" >"$target"
  fi
done
if command -v codex >/dev/null; then python3 "$here/tools/install-codex.py" "$force"; fi

echo "installed: ${#installed[@]} files"; [ ${#installed[@]} -gt 0 ] && printf '  %s\n' "${installed[@]}"
if [ ${#kept[@]} -gt 0 ]; then
  echo "kept (already there; --force refreshes scripts/skills/agents, never your config):"; printf '  %s\n' "${kept[@]}"
fi
cat <<'EOF'

Next:
  1. Edit ~/.claude/fleet/config.yaml (JQL, limits, quiet hours) and ~/.claude/fleet/repos.yaml (your projects → repos).
  2. Check: in Claude Code run `/fleet dry` (triage only, changes nothing).
  3. Background: ~/.claude/fleet/bin/fleetctl start   (schedule in ~/.claude/fleet/schedule.env; Mac setup: fleet/MAC-SETUP.md)
EOF
