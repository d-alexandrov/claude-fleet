#!/usr/bin/env bash
# Headless entry point (launchd, fleetctl, or manual).
#   fleet-run.sh run        -> full fleet run: scout, engineer, review, publish, notify
#   fleet-run.sh dry        -> scout only, changes nothing
#   fleet-run.sh inbox      -> Slack/Jira inbox digest → Slack DM
#   fleet-run.sh PROJ-1234   -> one specific ticket
#   fleet-run.sh watch      -> MR/PR feedback loop on published tickets; starts Claude only when there is new feedback
#   fleet-run.sh final PROJ-1234 -> fresh-context final pass (handoff → review → grill → publish); own lock per ticket,
#                              so a work run can start it in the background and carry on
# Runs locally because {{GIT_HOST}} is only reachable from the corporate network.
set -uo pipefail
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"
mode="${1:-run}"
arg="${2:-}"
if [ "$mode" = final ]; then
  [[ "$arg" =~ ^[A-Z][A-Z0-9]+-[0-9]+$ ]] || { echo "usage: fleet-run.sh final <TICKET-KEY>" >&2; exit 2; }
fi
fleet="$HOME/.claude/fleet"
mkdir -p "$fleet/runs" "$fleet/pids"

# fleetctl stop/pause leaves this flag; scheduled runs exit quietly. Manual runs pass FLEET_FORCE=1.
# The Slack listener keeps running while paused so "fleet resume" works from Slack.
if [ -f "$fleet/PAUSED" ] && [ "${FLEET_FORCE:-0}" != "1" ] && [ "$mode" != listen ]; then exit 0; fi

# Child jobs inherit the runtime that owns their ticket.
requested_runtime="${FLEET_RUNTIME:-}"
[ ! -r "$fleet/runtime.env" ] || source "$fleet/runtime.env"
export FLEET_RUNTIME="${requested_runtime:-${FLEET_RUNTIME:-claude}}"
case "$mode" in
  listen|inbox) lockname="$mode"; stage="$mode" ;;
  dry) lockname=work; stage=dry ;;
  final) lockname="final-$arg"; stage=orchestrate ;;
  watch) lockname=watch; stage=orchestrate ;;
  *) lockname=work; stage=orchestrate ;;
esac
model=$("$fleet/bin/fleet-model" "$FLEET_RUNTIME" "$stage" default) || exit 2
lock="$fleet/.lock-$lockname"
if ! mkdir "$lock" 2>/dev/null; then
  # stale lock from a crash/sleep? clear it if its pid is gone
  pid=$(cat "$fleet/pids/$lockname" 2>/dev/null || true)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then echo "fleet $lockname already running ($pid)"; exit 0; fi
  rm -rf "$lock"; mkdir "$lock"
fi
trap 'rm -rf "$lock" "$fleet/pids/$lockname"' EXIT

# Corporate network check: {{GIT_HOST}} must resolve (VPN up) for work runs.
if { [ "$lockname" = work ] || [ "$mode" = final ] || [ "$mode" = watch ]; } && ! nc -z -G 5 {{GIT_HOST}} 22 >/dev/null 2>&1; then
  echo "$(date '+%F %T') {{GIT_HOST}} unreachable (VPN down?) — skipping $mode" >> "$fleet/runs/skipped.log"
  exit 0
fi

# watch: a token-free check first; no new MR feedback → no Claude session, no log.
if [ "$mode" = watch ] && ! "$fleet/bin/fleet-mr-feedback.sh" --quiet; then exit 0; fi

if [[ "$mode" = listen || "$mode" = inbox ]]; then
  if (set -a; [ ! -r "$fleet/identity.env" ] || source "$fleet/identity.env"; python3 "$fleet/bin/fleet-poll.py" "$mode" "$fleet"); then exit 0; fi
fi

log="$fleet/runs/$(date +%F_%H%M%S)-${mode}${arg:+-$arg}.log"
cd "$HOME/projects"
# caffeinate keeps the Mac from idle-sleeping for as long as the run lasts.
case "$FLEET_RUNTIME" in
  claude) cmd=(claude -p "/fleet $mode${arg:+ $arg}" --model "$model" --permission-mode auto --output-format text) ;;
  codex)
    cmd=("${FLEET_CODEX_BIN:-codex}" exec --skip-git-repo-check --model "$model" "Use the installed \$fleet skill in $mode mode ${arg:+for $arg}. Use the Codex runtime.")
    ;;
  *) exit 2 ;;
esac
caffeinate -i -s "${cmd[@]}" </dev/null >"$log" 2>&1 &
echo $! > "$fleet/pids/$lockname"
wait $!
rc=$?
# Listener polls every few minutes: drop logs of idle polls, keep the ones that acted.
if [ "$mode" = listen ] && [ $rc -eq 0 ] && [ "$(wc -c <"$log")" -lt 400 ]; then rm -f "$log"; exit 0; fi
echo "$(date '+%F %T') $mode${arg:+ $arg} exit=$rc log=$log" >> "$fleet/runs/history.log"

# keep the last 300 logs
ls -1t "$fleet"/runs/*.log 2>/dev/null | grep -v -e history.log -e skipped.log | tail -n +301 | xargs -r rm -f
exit $rc
