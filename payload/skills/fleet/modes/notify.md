## Notify
Write the markdown to `~/.claude/fleet/runs/notify-<timestamp>.md`, run `~/.claude/fleet/bin/fleet-notify.sh "<title>" <file>`.
`SLACK=sent` → done. Otherwise use the Slack connector `mcp__claude_ai_Slack__slack_send_message` (load by exact name): `channel_id: {{SLACK_USER_ID}}`, `unfurl_app_links: false`, ≤ 5000 chars (split if longer).
**Every fleet Slack message starts with `:robot_face: *fleet* · `.** The listener uses this marker to tell fleet posts from the user's commands. (Slack messages to the user aren't MRs; rule 4 applies to MRs and commits.)
After sending: `fleet-state.sh set _msg_<message_ts> kind <grill|digest|needs-human|run-report|reply> keys "<PROJ-1 …>" items "<ids>"`.
If the connector is unavailable: `neuronet_chat` "Send me (Slack user {{SLACK_USER_ID}}) a DM from the Neuronet bot with exactly this text, nothing else, and reply only OK or the error:\n\n<markdown>".
These messages go only to the user. If every route fails, the macOS notification is the fallback; record `notify_failed`.
