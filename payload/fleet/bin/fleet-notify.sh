#!/usr/bin/env bash
# Deliver a notification to the user.
#   fleet-notify.sh <title> <markdown-file>
# Channels, in order:
#   1. Slack incoming webhook, if stored in the login keychain:
#        security add-generic-password -a "$USER" -s claude-fleet-slack-webhook -w '<https://hooks.slack.com/...>'
#   2. macOS notification (always, so you see something even when Slack is not set up).
# Prints SLACK=sent|no-webhook|failed so the caller can fall back to Neuronet DM delivery.
set -uo pipefail
title="$1"; file="$2"
body=$(cat "$file")

hook=$(security find-generic-password -a "$USER" -s claude-fleet-slack-webhook -w 2>/dev/null || true)
if [ -n "$hook" ]; then
  payload=$(jq -n --arg t "*$title*"$'\n'"$body" '{text:$t, mrkdwn:true}')
  if curl -fsS -m 20 -H 'Content-Type: application/json' -d "$payload" "$hook" >/dev/null; then
    echo "SLACK=sent"
  else
    echo "SLACK=failed"
  fi
else
  echo "SLACK=no-webhook"
fi

short=$(printf '%s' "$body" | tr '\n' ' ' | sed 's/[*_<>|]//g' | cut -c1-180)
osascript -e "display notification \"${short//\"/\'}\" with title \"${title//\"/\'}\"" >/dev/null 2>&1 || true
