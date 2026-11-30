#!/usr/bin/env python3
"""Exit 0 only on a complete, empty check. Any uncertainty runs the normal job."""
import base64
import json
import os
import sys
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen

def fetch(url, params, auth):
    req = Request(url + "?" + urlencode(params), headers={"Authorization": auth, "Accept": "application/json"})
    with urlopen(req, timeout=6) as response:
        return json.load(response)

def slack(method, **params):
    data = fetch("https://slack.com/api/" + method, params, "Bearer " + os.environ["SLACK_USER_TOKEN"])
    if data.get("ok") is not True:
        raise ValueError("Slack check unavailable")
    return data

def listener_empty(root):
    tickets = json.loads((root / "state.json").read_text())["tickets"]
    since = tickets["_listen"]["last_ts"]
    if slack("auth.test")["user_id"] != os.environ["SLACK_USER_ID"]:
        return False
    channel = os.environ["SLACK_SELF_DM_CHANNEL"]
    # Inspect recent parents as well as recorded fleet threads (including older approvals).
    week = datetime.now(timezone.utc) - timedelta(days=7)
    history = slack("conversations.history", channel=channel, oldest=min(float(since), week.timestamp()), limit=100)
    if history.get("has_more") or history.get("response_metadata", {}).get("next_cursor"):
        return False
    parents = set()
    for msg in history["messages"]:
        if Decimal(msg["ts"]) > Decimal(since):
            return False
        if msg.get("reply_count") and Decimal(msg.get("latest_reply") or "0") > Decimal(since):
            return False
        if msg.get("reply_count") and not msg.get("latest_reply"):
            return False
        parents.add(msg["ts"])
    for key in tickets:
        if key.startswith("_msg_") and key[5:] not in parents:
            data = slack("conversations.replies", channel=channel, ts=key[5:], oldest=since, limit=2)
            if data.get("has_more") or any(Decimal(msg["ts"]) > Decimal(since) for msg in data["messages"]):
                return False
    return True

def inbox_empty(root):
    state = json.loads((root / "inbox-state.json").read_text())
    if state.get("pending"):
        return False
    since = datetime.fromisoformat(state["since"].replace("Z", "+00:00"))
    # Search a superset of digest sources. Any candidate goes to the normal inbox worker.
    day = (since - timedelta(days=1)).date()
    if slack("auth.test")["user_id"] != os.environ["SLACK_USER_ID"]:
        return False
    matches = slack("search.messages", query=f"after:{day}", sort="timestamp", sort_dir="desc", count=1)["messages"]
    if matches["total"] and Decimal(matches["matches"][0]["ts"]) >= Decimal(str(since.timestamp())):
        return False
    site = os.environ["JIRA_SITE"]
    if urlsplit("https://" + site).hostname != site or not site.endswith(".atlassian.net"):
        return False
    creds = os.environ["JIRA_EMAIL"] + ":" + os.environ["JIRA_API_TOKEN"]
    auth = "Basic " + base64.b64encode(creds.encode()).decode()
    # Broad time window accommodates the Jira account's timezone.
    jql = f'(assignee=currentUser() OR reporter=currentUser() OR watcher=currentUser()) AND updated >= "{day}"'
    if fetch("https://" + site + "/rest/api/3/myself", {}, auth)["accountId"] != os.environ["JIRA_ACCOUNT_ID"]:
        return False
    data = fetch("https://" + site + "/rest/api/3/search/jql", {"jql": jql, "maxResults": 1, "fields": "updated"}, auth)
    return data["issues"] == [] and data.get("isLast") is True

if __name__ == "__main__":
    try:
        empty = {"listen": listener_empty, "inbox": inbox_empty}[sys.argv[1]](Path(sys.argv[2]))
    except Exception:
        empty = False
    sys.exit(0 if empty else 1)
