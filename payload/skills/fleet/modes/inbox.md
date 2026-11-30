## Inbox
1. `fleet-inbox-state.sh get` → `since`, `seen`. `until` = `date -u +%FT%TZ` now (never let an agent guess the time).
2. Spawn one `fleet-inbox` agent with `since`, `until`, `seen`, the `inbox:` config. Parse its JSON. Commit *your* `until`.
3. Drop items in `seen`. Nothing left and `notify_when_empty` false → commit the watermark, stop.
4. Quiet hours (`inbox.quiet_hours`, local): unless an item is `needs-you` from a VIP, `fleet-inbox-state.sh pending-add <file>`, commit, stop. Outside quiet hours, prepend `pending-take` output.
5. Deliver (see "Notify"): `Inbox — N need you, M FYI`.
6. Only after delivery succeeded: `fleet-inbox-state.sh commit <until> <ids...>`; otherwise leave it for the next run to retry.
