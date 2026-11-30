# Installing claude-fleet

## 1. Before you start
- **macOS** with the **Claude Code CLI** installed and signed in. For unattended runs, use `claude setup-token`.
- `brew install jq glab gh` (glab for GitLab, gh for GitHub; install what you use), then sign them in: `glab auth login --hostname <your-gitlab-host>` and/or `gh auth login`.
- Connectors on your Claude account: **Atlassian** (Jira) and **Slack**. A code-search MCP is optional.
- If your git host is only reachable over VPN, keep the VPN up. The fleet skips runs while the host is unreachable.
- Your repos under `~/projects` (missing ones are cloned on demand).

## 2. Get the skill
```bash
git clone https://github.com/d-alexandrov/claude-fleet ~/.claude/skills/claude-fleet
```

## 3. Run the installer
```bash
bash ~/.claude/skills/claude-fleet/install.sh
```
It creates everything the fleet needs:
- `~/.claude/fleet/identity.env`: your ids and hosts (mode 600, never shared)
- `config.yaml`, `repos.yaml`, `schedule.env` from templates
- the ledger `state.json` and the `runs/`, `memory/` and `handoffs/` folders
- the `fleet`, `fleet-status` and `fleet-manage` skills, plus the four `fleet-*` agents

The first time, it asks for:

| Value | Where to find it |
| --- | --- |
| `USER_NAME` | your full name |
| `SLACK_USER_ID` (`U…`) | Slack → your profile → ⋮ → *Copy member ID* |
| `SLACK_SELF_DM_CHANNEL` (`D…`) | Open the DM with yourself → click its name → bottom of *About* |
| `SLACK_HANDLE` | your @name without `@` |
| `JIRA_ACCOUNT_ID` | Jira → your profile; the id at the end of the URL (`/people/<id>`) |
| `JIRA_SITE` | e.g. `yourcompany.atlassian.net` |
| `GIT_HOST` | where MRs/PRs go, e.g. `gitlab.example.com` or `github.com` |

Unattended: pass them as env vars instead, e.g. `GIT_HOST=gitlab.example.com JIRA_SITE=acme.atlassian.net … bash install.sh`.

## 4. Configure
- `~/.claude/fleet/config.yaml`: which tickets (JQL), limits, quiet hours, VIP people and channels.
- `~/.claude/fleet/repos.yaml`: your projects → repositories, plus a **denylist** of repos the fleet must never touch.
- `~/.claude/fleet/schedule.env`: when work runs happen (default: weekdays 09:00, 13:00, 16:00, 19:00).

## 5. Try it, then turn it on
1. In Claude Code: `/fleet dry`. This triages your tickets and changes nothing.
2. One ticket by hand: `/fleet PROJ-123`.
3. Background jobs (launchd): `~/.claude/fleet/bin/fleetctl start`. Power, VPN and permissions: `~/.claude/fleet/MAC-SETUP.md`.

## Using it
- **Slack:** the fleet posts in your self-DM, and each post starts with :robot_face: *fleet*. Reply in a post's thread to answer it: `yes` accepts its recommendations, `Q2: …` answers one question, and `go` tells it to start. Commands: `fleet status | pause | resume | run | run PROJ-123 | skip PROJ-123`.
- **Claude Code:** "how is the fleet" (`fleet-status`); "pause the fleet", "skip PROJ-123" or "stack these tickets" (`fleet-manage`).
- **Review comments:** once an MR is open, the `watch` job handles new comments every 10 minutes. List your automated reviewers in `config.yaml` → `mr_feedback.bots`.
- **Splitting:** say "split the task" or "break it down", and the fleet suggests a stacked split (ordered steps, one final MR).
- **Terminal:** `~/.claude/fleet/bin/fleetctl status | pause | resume | stop | run <mode> | run final <KEY> | run watch | logs`.

## Update
```bash
git -C ~/.claude/skills/claude-fleet pull && bash ~/.claude/skills/claude-fleet/install.sh --force
```
This refreshes the scripts, skills and agents. It never touches your identity, config, repo map, schedule, ledger or logs.

## Uninstall
```bash
~/.claude/fleet/bin/fleetctl uninstall
```
Then delete `~/.claude/fleet`, `~/.claude/skills/{fleet,fleet-status,fleet-manage,claude-fleet}` and `~/.claude/agents/fleet-*.md`.

## Codex and Claude routing

Both runtimes share the ledger, worktrees and schedules under `~/.claude/fleet`. The installer also generates Codex roles and skills when the Codex CLI is available. Select the background runtime with `FLEET_RUNTIME=codex` or `FLEET_RUNTIME=claude` in `~/.claude/fleet/runtime.env`. The default is Claude. Set `FLEET_CODEX_BIN` to an absolute executable path when launchd cannot find Codex. Interactive runs use their current runtime.

Inbox and triage use Luna or Haiku. Routine coding and independent review use Sol or Sonnet. Astra or Opus requires the ticket owner's Slack approval for the named model and stages. A routine standalone change can publish after one independent review on the current commit and base. Stacks and higher-risk changes receive a fresh review. See the installed fleet skill for dispatch and approval details.

Listener preflight can use an existing `SLACK_USER_TOKEN`. Inbox preflight also needs `JIRA_EMAIL` and `JIRA_API_TOKEN` for the configured Jira user. Supply these through the runner environment. A missing credential, incomplete response or inconclusive check falls back to the normal connector job. Checks leave watermarks untouched.
