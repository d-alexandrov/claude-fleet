---
name: fleet-status
description: Answer any question about how the user's Claude fleet (the autonomous Jira → Draft MR pipeline running in the background via launchd) is doing — status, what it's working on, which MRs it opened, which tickets wait on the user's grilling answers, last runs, failures, inbox digests, whether it's paused or the Mac/VPN is blocking it. Read-only. TRIGGER on "how is the fleet", "fleet status", "what did the fleet do", "any MRs", "what's the fleet working on", "is the fleet running", "why did the fleet fail", "what's waiting on me", "fleet report", "/fleet-status".
argument-hint: "[question or ticket key]"
---

# Fleet status (read-only)

The fleet runs in the background (launchd jobs `com.claude-fleet.{work,inbox,listen,awake}`); this session only **reads** it. Files: `~/.claude/fleet/` (README.md explains the layout).

1. Snapshot, no tokens spent by the fleet: run `~/.claude/fleet/bin/fleet-report` (add `--mr` when the question is about MRs/PRs; it then asks glab/gh for each MR's live state). `--json` gives the raw data.
2. Drill down only as far as the question needs:
   - A ticket: `~/.claude/fleet/bin/fleet-state.sh get <KEY>` (status, branch, worktree, MR, guidance = the user's grilling answers so far, reason). For its code: `git -C <worktree> log --oneline origin/<base>..HEAD` and `git -C <worktree> diff --stat origin/<base>...HEAD`.
   - A run ("what happened at 13:00", "why did it fail"): the log path is in the report's recent runs; read its tail. Reports also land in `~/.claude/fleet/runs/*.md`. launchd stderr: `~/.claude/fleet/runs/launchd-<job>.err`.
   - Pending grilling: tickets with status `grilling`. The questions live in the Slack self-DM thread (`slack_ts` in the ledger). Quote the round from the latest run report, or read the thread with the Slack connector (`slack_read_thread`, channel `{{SLACK_SELF_DM_CHANNEL}}`).
   - MR details: `glab mr view <url>` / `gh pr view <url>` (read-only).
   - MR feedback: `~/.claude/fleet/bin/fleet-mr-feedback.sh` (token-free) lists new review comments per published MR. Rounds done: ledger `feedback_rounds`. Logs: `runs/*-watch.log`.
   - Skipped runs: `~/.claude/fleet/runs/skipped.log` (VPN down → {{GIT_HOST}} unreachable).
3. Answer like a teammate giving a standup update: first a one-line verdict (healthy / paused / blocked on X / needs your answers on N tickets), then only the useful specifics. Use links for MRs and Jira (`https://{{JIRA_SITE}}/browse/<KEY>`). Put next actions for the user last, and only real ones.

Never change anything from this skill: no `fleetctl`, no ledger writes, no Slack/Jira writes. If the user wants an action, use the `fleet-manage` skill.
