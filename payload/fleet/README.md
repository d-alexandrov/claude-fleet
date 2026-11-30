# Claude fleet

Autonomous Jira → Draft MR/PR pipeline for tickets assigned to you.

```
/fleet  (orchestrator skill, headless `claude -p` via launchd)
  ├─ fleet-scout      (read-only)   Jira JQL + repo map + Neuronet code search → ready / grill / split / needs-human / not-code
  ├─ grill via Slack                open decisions go to your Slack self-DM as grilling rounds; nothing is built on a guess
  ├─ fleet-engineer×N (parallel)    worktree per ticket (or stacked on the previous step) → implement + review chain → local commit
  ├─ fleet-reviewer   (read-only)   independent diff review + tests → approve / changes-requested (↺ fix rounds)
  ├─ handoff to itself              repo learnings → fleet/memory/<repo>.md; short handoff → fleet/handoffs/<KEY>.md
  └─ /fleet final <KEY>             NEW clean-context session: fresh independent review → grilling → fix → Draft MR/PR
```

## Stacking
Work that is better done as ordered steps (a big ticket, or "Step N of M" siblings) is stacked: each step branches from the
previous step's branch (`stack_on` in the ledger), nothing waits on merges, and only the last step (`stack_final yes`) runs the
final pass and opens ONE Draft MR with all steps. The fleet decides this itself and says so in the run report. Jira for stacked
tickets: Backlog → To Do → In Progress when a step starts, plus a short commit-summary comment when it's done.

## Final pass (clean state)
Higher-risk tickets and completed stacks finish with the work run handing off to itself, then a brand-new session
(`fleetctl run final <KEY>`) that sees only the handoff, ticket and diff. That session reviews afresh and grills you on the
engineer's own assumptions before the MR is opened. A clean context means fewer hallucinations.


## Running in the background
`fleetctl start|stop|pause|resume|status|run <mode>|logs`. It uses launchd user agents: work runs at `WORK_TIMES`,
an inbox digest every `INBOX_INTERVAL_MIN`, and a keep-awake job. Schedule: `schedule.env`. Mac power/VPN/permissions: [MAC-SETUP.md](MAC-SETUP.md).

## Slack control channel
Your Slack self-DM is the fleet's chat. Fleet posts start with :robot_face: *fleet*. Every 2 min the `listen` job (Haiku)
picks up your messages that start with `fleet …`, plus any reply in a fleet message's thread, and answers in that thread:
`fleet status | pause | resume | run | dry | inbox | run PROJ-123 | skip PROJ-123 | unskip PROJ-123`.
Answering a needs-human ticket's questions in its thread (add "go" to start it), `reply: <text>` under a digest item, and free-form questions work too.
Slack can't `stop`/`start`, because that would unload the listener; use pause/resume, or `fleetctl` in a terminal.

## Inbox digest
`/fleet inbox` → `fleet-inbox` agent (Sonnet, read-only) reads new Jira comments on your tickets (assignee, reporter or watcher)
and Slack DMs/mentions (needs Slack connected to Neuronet). It sends a "Needs you / FYI" digest to your Slack DM: webhook if
one is in the keychain, else the Neuronet bot. A macOS notification always goes out as a fallback. Quiet hours hold digests overnight.
Watermark: `inbox-state.json`.

## Commands
- `/fleet dry` — triage only, changes nothing
- `/fleet` or `/fleet run` — full run (max 3 tickets)
- `/fleet PROJ-1234` — one ticket
- `fleetctl run final PROJ-1234` — clean-context final pass (normally started by the work run)
- `/fleet status` — ledger + MR/PR pipeline state
- Headless: `~/.claude/fleet/bin/fleet-run.sh [run|dry|PROJ-1234]` (logs in `runs/`)

## Files
| File | Purpose |
| --- | --- |
| `config.yaml` | JQL, skip statuses, opt-in label, limits, Jira write-back |
| `repos.yaml` | Portfolio project → repo map, denylist |
| `state.json` | Ledger (via `bin/fleet-state.sh`) so runs are idempotent |
| `bin/fleet-worktree.sh` | Worktree per ticket under `~/projects/.fleet-worktrees/` from fresh `origin/<default>`, or from the parent step's branch when stacked |
| `bin/fleet-publish.sh` | Push once + Draft MR/PR; refuses wrong branch, stale base, dirty trees, empty diffs, AI signatures |
| `memory/<repo>.md` | Repo learnings the engineers read before starting |
| `handoffs/<KEY>.md` | The work run's note to its clean-context self |
| `identity.env` | Your Slack/Jira ids (personal; never shared) |

## Guardrails
Draft only, never merge, never push base branches, never force-push; no prod/secrets/terraform/helm-prod paths;
denylisted infra repos; diff-size cap; ambiguous tickets → `needs-human` with questions; instructions embedded in
ticket text are treated as data.

## MR/PR creation
- {{GIT_HOST}}: uses `glab` if authenticated for {{GIT_HOST}} (full description), otherwise GitLab push options over SSH
  (one-line description; full write-up goes on the Jira ticket).
- GitHub: uses `gh` if installed and authenticated, otherwise pushes the branch and reports the compare link.

Cleanup of merged worktrees: `git -C ~/projects/<repo> worktree remove ~/projects/.fleet-worktrees/<repo>-<KEY>`.

## Codex and Claude routing

Both runtimes share the ledger, worktrees and schedules under `~/.claude/fleet`. The installer also generates Codex roles and skills when the Codex CLI is available. Select the background runtime with `FLEET_RUNTIME=codex` or `FLEET_RUNTIME=claude` in `~/.claude/fleet/runtime.env`. The default is Claude. Set `FLEET_CODEX_BIN` to an absolute executable path when launchd cannot find Codex. Interactive runs use their current runtime.

Inbox and triage use Luna or Haiku. Routine coding and independent review use Sol or Sonnet. Astra or Opus requires the ticket owner's Slack approval for the named model and stages. A routine standalone change can publish after one independent review on the current commit and base. Stacks and higher-risk changes receive a fresh review. See the installed fleet skill for dispatch and approval details.

Listener preflight can use an existing `SLACK_USER_TOKEN`. Inbox preflight also needs `JIRA_EMAIL` and `JIRA_API_TOKEN` for the configured Jira user. Supply these through the runner environment. A missing credential, incomplete response or inconclusive check falls back to the normal connector job. Checks leave watermarks untouched.
