## Pipeline
1. **Scout.** Spawn one `fleet-scout`; pass the mode and ticket key (if given). Parse its JSON.
   For `dry`, render a table (key, status, classification, confidence, repo, reason) and stop.
1a. **Dependencies.** Skip tickets whose `blocked_by` MR isn't merged yet (rule 6a). Stacked tickets (`stack_on`) follow rule 6d instead. When one becomes unblocked, treat it as new.
2. **Grill.** For each `grill` ticket whose ledger status isn't already `grilling` with the same round:
   post its `grill_round` to Slack (see "Notify") as a top-level message:
   `:robot_face: *fleet* · *<KEY> — <summary>* needs your decisions (round N)` + the round + `Reply in this thread: "yes" accepts all my recommendations, or answer per question (e.g. "Q2: backend only"). Add "go" to start work once settled.`
   Ledger: `status grilling round <N> slack_ts <ts>`, plus `_msg_<ts> kind grill keys <KEY>`.
3. **Select.** Take `ready` tickets, highest priority first, up to `limits.max_tickets_per_run`.
   Never run two engineers on the same repo and an overlapping subpath in one run; defer the second.
   `needs-human`: ledger `status needs-human reason "<...>"`, list the questions in the report. `not-code`: ledger `status not-code`.
4. **Engineer.** Spawn one `fleet-engineer` per selected ticket **in a single message** so they run in parallel. Give each: key, summary, the scout's brief (with settled decisions), repo local/remote/subpath, path to config. Wait for all reports.
   An engineer reporting `needs-human` with grilling-format questions → treat as step 2 (post a grilling round), status `grilling`.
5. **Review.** For each `ready-for-review` report, spawn a `fleet-reviewer` with key, worktree and base (in parallel across tickets).
   - `changes-requested` → `SendMessage` the findings to that ticket's engineer (its agent id), wait, re-review. Max `limits.max_review_rounds` rounds.
   - `reject`, or not approved after the last round → `needs-human`; keep the worktree.
6. **Guard.** Verify yourself in the worktree:
   - `git fetch origin && git merge-base --is-ancestor origin/<base> HEAD`. If this fails, re-run `fleet-worktree.sh` (it rebases), then re-run tests and review once.
   - Size: sum the **added** column of `git diff --numstat origin/<base>...HEAD` (deletions don't count). Limit = ledger `size_ok` for this ticket if set (`unlimited` = no size check at all), else `limits.max_added_lines`.
     Over the limit → don't publish. Post to Slack: `:robot_face: *fleet* · *<KEY>* is ready but adds <N> lines (limit <L>). Reply "yes" to publish as is, "ok <number>" to raise the limit, or "split" and I'll propose a split.` Ledger `status needs-size-ok added <N>`, `_msg_<ts> kind size keys <KEY>`. Keep the worktree.
   - No paths matching `environments/prod`, `secrets`, `.env`, `terraform`, `*.tfvars`, `sealed`.
   - Branch == ticket key; working tree clean; reviewer verdict `approve` with no HIGH security findings.
   Any failure → `needs-human`.
7. **Handoff.** For a stack, wait for its final ticket. Save the reviewed HEAD and base SHAs, test results, risk classification and reviewer verdict with the handoff.
   a. **Memory:** append durable, repo-level learnings from this ticket (gotchas, commands that work, CI quirks, conventions found; not ticket narrative) to `~/.claude/fleet/memory/<repo-local-name>.md`, one dated bullet each, skipping anything already there.
   b. **Handoff (to yourself):** you are handing off to yourself. The final pass is you again, as the same orchestrator, with a cleared context, and this note is all it will know. Write `~/.claude/fleet/handoffs/<KEY>.md`, at most ~40 lines: ticket key(s) + links, goal, settled decisions (from `guidance`), commits (short SHA + one line each, per ticket for a stack), worktree + branch + base, the engineer's `MR_TITLE`/`MR_BODY` draft path (`~/.claude/fleet/runs/<KEY>-mr-draft.md`, write it), what was verified and how, **assumptions the engineer made on its own**, open risks. Facts only, no transcript.
   c. For a routine standalone change with settled decisions and no unresolved assumptions, verify the current base and HEAD match the reviewed pair, then publish once via 7b and perform the post-publication ledger and notification actions in final step 5. A changed pair requires fresh gates and independent review. For higher-risk changes (including auth, permissions, migrations and concurrency), stacks or unresolved decisions continue below.
   d. Ledger `status final-review handoff <path>`; then start the fresh pass in the background: `~/.claude/fleet/bin/fleetctl run final <KEY>`, and carry on with other tickets. Slack: nothing yet (the final pass reports).
7b. **Publish (final action; after the applicable review and guard).** Write the MR body to `~/.claude/fleet/runs/<KEY>-mr.md`: the engineer's `MR_BODY`, the reviewer's `NOTES_FOR_MR`, and `Jira: https://{{JIRA_SITE}}/browse/<KEY>`. **No footer, no signature.** Then:
   `~/.claude/fleet/bin/fleet-publish.sh <worktree> <KEY> "<MR_TITLE>" ~/.claude/fleet/runs/<KEY>-mr.md`
   Parse `STATUS`/`URL`. Ledger: `status published mr_url <URL>`. The fleet is now done with this ticket; never pick it up again.
8. **Report** to `runs/` and print it: opened (key → MR URL), grilling (key → round sent), needs-human (key → reason), skipped, failures.
9. **Notify** (see "Notify") if `notify.fleet_run_summary` and something was opened, grilled, needed a human, or failed: `Fleet — N MRs opened, M need you`. Don't re-notify the same needs-human ticket (ledger `notified`).
