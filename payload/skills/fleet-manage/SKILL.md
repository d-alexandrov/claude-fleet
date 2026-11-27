---
name: fleet-manage
description: Control the user's Claude fleet from any Claude session — pause/resume/stop/start it, start a run now (full, dry, inbox, one ticket), skip or unskip a ticket, answer a ticket's grilling questions, change the schedule or limits, clean up worktrees of merged MRs. TRIGGER on "split the task", "break it down", "do it in steps", "subtasks" (→ suggest stacked mode), "pause the fleet", "resume the fleet", "stop/start the fleet", "run the fleet now", "fleet run PROJ-…", "skip PROJ-…", "answer the fleet's questions on PROJ-…", "change fleet schedule", "fleet quiet hours", "clean up fleet worktrees", "/fleet-manage".
argument-hint: "<what to do>"
---

# Fleet control

The fleet runs in the background; this skill drives it with the same tools the Slack listener uses. Always confirm what you did with a quick `~/.claude/fleet/bin/fleet-report` line.

| User wants | Do |
| --- | --- |
| pause / resume | `fleetctl pause` / `fleetctl resume` (jobs stay loaded; the Slack listener keeps working) |
| stop / start | `fleetctl stop` (unloads every job, including the Slack listener, and kills running sessions) / `fleetctl start` (reloads from `schedule.env`) |
| run now | `fleetctl run run`, `fleetctl run dry`, `fleetctl run inbox`, `fleetctl run PROJ-123`. It runs in the background and ignores pause. Don't run `/fleet` inside this chat: it would block the conversation for the whole run. Say it started; the report arrives in Slack, and `fleet-status` can follow it. |
| skip / unskip a ticket | `~/.claude/fleet/bin/fleet-state.sh set PROJ-123 status skipped` / `... status new` |
| answer grilling questions / give guidance | Read the current round: the ledger, or the Slack thread `slack_ts` (channel `{{SLACK_SELF_DM_CHANNEL}}`). Append to guidance: get the existing `guidance`, then `fleet-state.sh set PROJ-123 guidance "<existing>\nRound N: <user's answers verbatim; 'yes' = copy round N's recommendations>" status revisit`. Then `fleetctl run PROJ-123`: the scout asks the next round in Slack or marks the ticket ready and builds it. Also post a short note in the Slack thread (marker `:robot_face: *fleet* · `) saying it was answered from Claude Code, so the thread stays the single history. |
| schedule (work times/days, inbox/listener interval, keep-awake) | Edit `~/.claude/fleet/schedule.env`, then `fleetctl start`. Check nothing is running first (`fleet-report`), because reloading kills running jobs. |
| limits, ticket selection, quiet hours, VIPs | Edit `~/.claude/fleet/config.yaml`. It's read on every run, so no reload is needed. |
| clean up after merged MRs | For tickets with status `published`: check the MR with `glab mr view <url>` / `gh pr view <url>`. If merged or closed: `git -C ~/projects/<repo> worktree remove <worktree>`, delete the local branch `git -C ~/projects/<repo> branch -D <KEY>`, `fleet-state.sh set <KEY> status done`. List what you removed. Only delete merged/closed ones. |
| the user says "split the task" / "break it down" / "in steps" / "subtasks" / "too big for one MR" | **Suggest stacked mode first**: propose the ordered steps (one line of scope each), and say each step builds on the previous one, with one final MR. On their yes, create full tickets under the epic (never sub-tasks) and set up the stack (next row). If they want separate MRs, make plain tickets without `stack_on`. |
| MR review comments / automated reviewers | The `watch` job handles them on its own (fleet skill, "MR feedback"). Now: `fleetctl run watch`. Stop watching one MR: `fleet-state.sh set <KEY> watch no`. Bots to act on: `mr_feedback.bots` in config.yaml. |
| stack tickets ("do these as one branch / one MR") | Order them. For each step after the first: `fleet-state.sh set <KEY> stack_on <PREV> blocked_by ""`. On the last one also set `stack_final yes`. The first step needs no field. If a step already has a Draft MR the user wants folded in, close it only on their word (`glab mr close <n>`), then set that step to `status stacked`. Then `fleetctl run <next KEY>`. See the fleet skill, rule 6d. |
| hold a ticket until later | `fleet-state.sh set <KEY> status skipped reason "held until <when>"`. Release it with `status new` (or `blocked` when it's stacked), then `fleetctl run <KEY>`. |
| final pass by hand | `fleetctl run final <KEY>` (a clean-context review + grill + MR for a ticket in `final-review`) |
| redo a ticket | Only if the user explicitly asks. Rule: the fleet never touches a published branch/MR. Clear the ledger entry, and the user must delete or rename the old branch themselves. Tell them that. |

Never create Jira sub-tasks. Split work into full Engineering Tasks under the epic, assigned to the user. Per-ticket size override: `fleet-state.sh set <KEY> size_ok unlimited` (or a number).

Hard rules hold here too (see `~/.claude/skills/fleet/SKILL.md`): the fleet never merges, approves, marks MRs ready, adds reviewers, or pushes twice. It never adds Claude signatures, and never edits `repos.yaml`'s denylist on its own initiative.
