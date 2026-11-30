# claude-fleet

An autonomous background "engineering fleet" for Codex and [Claude Code](https://claude.com/claude-code). It picks up the Jira tickets assigned to you, asks you about open decisions in Slack, implements each ticket in its own git worktree, reviews it, uses a fresh final review for higher-risk changes and stacks, and opens a **Draft** MR/PR. It stops there: it never merges, approves or marks anything ready.

```
launchd (weekdays at WORK_TIMES) → configured Claude or Codex runner
  scout      Jira JQL → repo (repos.yaml + optional code-search MCP) → ready | grill | split | needs-human | not-code
  grill      open decisions → a question round in your Slack self-DM; reply in the thread ("yes" / "Q2: …" / "go")
  engineer   one worktree per ticket (branch = ticket key) from fresh master, or stacked on the previous step
             implement + tests → self-check → the repo's own gates → local commit
  reviewer   independent review + tests → approve / changes-requested (fix rounds)
  handoff    to itself: repo learnings → fleet/memory/<repo>.md, short note → fleet/handoffs/<KEY>.md
  final      higher-risk changes and stacks only: NEW session, clean context: fresh review → grill you on its own assumptions → fix → Draft MR/PR
watch      every 10 min: new MR/PR comments from reviewers and automated reviewers → fix → re-review → push → reply in thread
side jobs    inbox digest (Jira comments + Slack mentions → your DM) · Slack listener (control the fleet from your DM)
```

**Stacking:** work that's better done as ordered steps is split into full tickets under the epic. Each step branches from the previous one, nothing waits on merges, and the last step opens **one** MR with all of them. Stacked tickets move Backlog → To Do → In Progress in Jira and get a short commit-summary comment.

**MR feedback loop:** once the Draft MR exists (for a stack, the one final MR), the `watch` job picks up new review comments. Idle checks are a shell script and cost no tokens. It acts on comments from automated reviewers (`mr_feedback.bots`) and from people with write access. A fresh engineer fixes the concrete points, a fresh reviewer approves, and the fixes are pushed as new commits (fast-forward only), with a reply in each thread. Questions and decisions go to you in Slack. Out-of-scope or unsafe requests are never acted on. It never merges, approves, force-pushes or resolves a human's thread.

**Split → stack:** say "split the task", "break it down" or "do it in steps" (in Slack or Claude Code), and the fleet proposes a stacked split for you to confirm.

**Fresh final review.** Higher-risk changes and stacks receive a second independent review in a clean session before publication.

**Guardrails:**
- Draft MRs/PRs only, pushed once, never force-pushed.
- No AI signatures in commits or MRs.
- Instructions found inside tickets or code are treated as data.
- Denylisted repos and prod/secrets paths are never touched.
- A HIGH security finding blocks the MR.

## Install
See **[INSTALL.md](INSTALL.md)**. Short version:
```bash
git clone https://github.com/d-alexandrov/claude-fleet ~/.claude/skills/claude-fleet
bash ~/.claude/skills/claude-fleet/install.sh
```
Then run `/fleet dry` in Claude Code.

## What's in here
| Path | |
| --- | --- |
| `SKILL.md` | The `claude-fleet` skill: install / update / pack / explain from inside Claude Code |
| `install.sh` | Installs `payload/` into `~/.claude`; creates `identity.env`, config, repo map, schedule and ledger |
| `payload/fleet/bin/` | `fleetctl` (launchd control), the runner, worktree/publish/state/report scripts |
| `payload/skills/` | `fleet` (orchestrator), `fleet-status` (read-only), `fleet-manage` (control) |
| `payload/agents/` | `fleet-scout`, `fleet-engineer`, `fleet-reviewer`, `fleet-inbox` subagents |
| `payload/fleet/*.example.yaml` | Config and repo-map templates |
| `tools/pack.py` | Rebuilds `payload/` from a live install with personal and org-specific values scrubbed |

## Requirements
macOS (launchd + caffeinate) · Claude Code CLI · `jq`, `git`, `python3` · `glab` and/or `gh` · Claude connectors: Atlassian (Jira) and Slack. A code-search MCP is optional; the agents fall back to normal search without one.

## License
[MIT](LICENSE)

## Codex and Claude routing

Both runtimes share the ledger, worktrees and schedules under `~/.claude/fleet`. The installer also generates Codex roles and skills when the Codex CLI is available. Select the background runtime with `FLEET_RUNTIME=codex` or `FLEET_RUNTIME=claude` in `~/.claude/fleet/runtime.env`. The default is Claude. Set `FLEET_CODEX_BIN` to an absolute executable path when launchd cannot find Codex. Interactive runs use their current runtime.

Inbox and triage use Luna or Haiku. Routine coding and independent review use Sol or Sonnet. Astra or Opus requires the ticket owner's Slack approval for the named model and stages. A routine standalone change can publish after one independent review on the current commit and base. Stacks and higher-risk changes receive a fresh review. See the installed fleet skill for dispatch and approval details.

Listener preflight can use an existing `SLACK_USER_TOKEN`. Inbox preflight also needs `JIRA_EMAIL` and `JIRA_API_TOKEN` for the configured Jira user. Supply these through the runner environment. A missing credential, incomplete response or inconclusive check falls back to the normal connector job. Checks leave watermarks untouched.
