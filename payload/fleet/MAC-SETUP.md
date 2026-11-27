# Keeping the Mac ready for the fleet

The fleet runs as **launchd user agents** in your login session (`fleetctl start`). They survive closing the
terminal and the Claude app, and restart after a reboot once you log in. They stop when the Mac sleeps,
you log out, or the VPN drops.

## 1. Done for you by `fleetctl start` (no admin rights)
- `com.claude-fleet.awake` runs `caffeinate -s` (set `KEEP_AWAKE` in `schedule.env`): no idle sleep while on the charger.
- Every run is wrapped in `caffeinate -i`, so a run in progress doesn't get cut off by idle sleep.
- launchd catches up on a scheduled run that was missed during sleep the next time the Mac wakes.
- Work runs are skipped, and logged to `runs/skipped.log`, when `{{GIT_HOST}}` is unreachable.

## 2. Power settings (needs your password, run once)
```bash
sudo pmset -c sleep 0 disksleep 0 powernap 1 tcpkeepalive 1 womp 1
```
`-c` means "on charger only", so battery behaviour doesn't change. The display can still turn off; that doesn't matter.

Wake the Mac on weekday mornings in case it did go to sleep (adjust the time to just before the first `WORK_TIMES`):
```bash
sudo pmset repeat wakeorpoweron MTWRF 08:55:00
```
Check with `pmset -g` and `pmset -g sched`. To undo: `sudo pmset repeat cancel` and `sudo pmset -c sleep 1`.

The fleet stops when the lid closes, unless an external display is connected (clamshell). You can force it with
`sudo pmset -a disablesleep 1`, but then the laptop also stays awake inside a bag. Not recommended.

## 3. System Settings
- **Battery → Options → "Prevent automatic sleeping on power adapter when the display is off"**: On.
- **General → Login Items & Extensions → Allow in the Background**: the first `fleetctl start` adds
  `fleet-run.sh` and `caffeinate`. Make sure both are allowed, and not switched off by mistake.
- **Notifications**: allow notifications from *Script Editor*. This is the macOS fallback for fleet notifications.
- **Lock Screen**: locking the screen is fine. **Don't log out**: the jobs and the keychain where Claude stores its
  login only run while you are logged in. After a reboot, log in once.
- **General → Software Update → Automatic updates**: either turn off "Install macOS updates", or remember to log in
  after an overnight update restart.

## 4. Network / VPN
`{{GIT_HOST}}` only resolves on the corporate network. Set the VPN client to **connect automatically / always-on**
(and to reconnect after wake). Without it, work runs are skipped. Inbox runs still work, because Jira and Slack are cloud services.

## 5. Accounts the fleet uses
| What | How | Check |
| --- | --- | --- |
| Claude Code login | stored in the keychain by `claude` | `fleetctl run dry`, then `fleetctl logs` |
| Jira/Confluence | Atlassian connector | same |
| Slack **reading** (DMs, mentions) | Connect Slack to Neuronet: `/neuronet-login` in Slack | `fleetctl run inbox`; the digest no longer says "Slack not read" |
| Slack **delivery** | Neuronet bot DM (default), or your own incoming webhook in the keychain (below) | you receive the digest |
| GitLab MRs | SSH push options (works now); optional `glab auth login --hostname {{GIT_HOST}}` for full MR descriptions | |
| GitHub PRs | `brew install gh && gh auth login` | |

Optional webhook delivery (most reliable; needs a Slack app with an incoming webhook posting to your DM or a private channel):
```bash
security add-generic-password -a "$USER" -s claude-fleet-slack-webhook -w 'https://hooks.slack.com/services/…'
```

## 6. Daily control
```bash
fleetctl status          # jobs, pause flag, running sessions, last runs, power, VPN
fleetctl stop            # unload everything + kill running sessions
fleetctl start           # (re)load from schedule.env
fleetctl pause / resume  # keep jobs loaded, skip runs
fleetctl run inbox       # run now: run | dry | inbox | PROJ-1234
fleetctl logs 100
```
