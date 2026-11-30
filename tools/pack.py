#!/usr/bin/env python3
"""Rebuild this skill's payload/ from a live fleet install (~/.claude), swapping personal values for placeholders.

usage: python3 pack.py            # reads ~/.claude, writes ../payload
Personal state (ledger, logs, inbox watermark, handoffs, memory, pids, one-off scripts) is never packed.
Values to scrub come from ~/.claude/fleet/identity.env (written by install.sh), or the PACK_* env vars,
plus optional org-specific rules from ~/.claude/fleet/pack-private.json.
"""
import json, os, re, shutil, sys
from pathlib import Path

HOME = Path.home() / ".claude"
OUT = Path(__file__).resolve().parent.parent / "payload"

FILES = (
    [f"fleet/bin/{n}" for n in (
        "fleetctl", "fleet-model", "fleet-poll.py", "fleet-run.sh", "fleet-work", "fleet-inbox", "fleet-listen", "fleet-state.sh",
        "fleet-inbox-state.sh", "fleet-notify.sh", "fleet-worktree.sh", "fleet-publish.sh", "fleet-report",
        "fleet-watch", "fleet-mr-feedback.sh", "fleet-push-update.sh")]
    + [f"skills/fleet/modes/{mode}.md" for mode in ("work", "final", "watch", "listen", "inbox", "notify")]
    + ["fleet/README.md", "fleet/MAC-SETUP.md", "fleet/schedule.env",
       "skills/fleet/SKILL.md", "skills/fleet-status/SKILL.md", "skills/fleet-manage/SKILL.md",
       "agents/fleet-scout.md", "agents/fleet-engineer.md", "agents/fleet-reviewer.md", "agents/fleet-inbox.md"]
)
# Live config files are packed as *.example so an install never overwrites someone's own config.
EXAMPLES = {"fleet/config.yaml": "fleet/config.example.yaml"}  # repos.example.yaml is generated (REPOS_EXAMPLE)


KEYS = ("SLACK_USER_ID", "SLACK_SELF_DM_CHANNEL", "JIRA_ACCOUNT_ID", "USER_NAME", "SLACK_HANDLE", "GIT_HOST", "JIRA_SITE")

# Org-specific scrub rules live OUTSIDE this repo, in ~/.claude/fleet/pack-private.json:
#   {"generic": [[regex, replacement], ...],   # applied first (hosts, wiki links, ticket keys, internal names)
#    "forbidden": "regex"}                      # pack fails if this still matches anything in payload/
# Keeping them private means the rules themselves don't leak what they hide.
PRIVATE = HOME / "fleet" / "pack-private.json"
_priv = json.loads(PRIVATE.read_text()) if PRIVATE.exists() else {"generic": [], "forbidden": ""}
GENERIC = [(pat, rep) for pat, rep in _priv.get("generic", [])]
FORBIDDEN = re.compile(_priv["forbidden"]) if _priv.get("forbidden") else None

REPOS_EXAMPLE = """# Project → repository map. The scout matches a ticket's project/epic wording to these entries first,
# then confirms with code search. `local` is relative to ~/projects; missing clones are cloned on demand.
# `stack` is a hint for the engineer (go, ts-frontend, python, rust, ...).

projects:
  Example Service:
    priority: P1
    repos:
      - {local: example-service,  remote: git@{{GIT_HOST}}:your-group/example-service.git,  stack: go}
      - {local: example-frontend, remote: git@{{GIT_HOST}}:your-group/example-frontend.git, stack: ts-frontend}
  Example Library:
    priority: P2
    repos:
      - {local: example-lib, remote: git@github.com:your-org/example-lib.git}

# Repos the fleet must never modify (infra, prod config, data). Matched as substrings of the remote URL.
denylist:
  - git@{{GIT_HOST}}:infra/terraform.git
  - git@{{GIT_HOST}}:infra/helm-prod.git
"""


def identity():
    vals = {}
    p = HOME / "fleet" / "identity.env"
    if p.exists():
        for line in p.read_text().splitlines():
            m = re.match(r'^([A-Z_]+)="?(.*?)"?$', line.strip())
            if m:
                vals[m.group(1)] = m.group(2)
    for k in KEYS:
        vals[k] = os.environ.get("PACK_" + k, vals.get(k, ""))
    missing = [k for k, v in vals.items() if not v]
    if missing:
        sys.exit(f"pack: set {', '.join(missing)} in ~/.claude/fleet/identity.env or as PACK_<NAME> env vars")
    return vals


def scrub(text, vals):
    for pat, rep in GENERIC:
        text = re.sub(pat, rep, text)
    # longest first so a full name is replaced before any part of it
    for k, v in sorted(vals.items(), key=lambda kv: -len(kv[1])):
        text = text.replace(v, "{{" + k + "}}")
    return text


def main():
    vals = identity()
    if OUT.exists():
        shutil.rmtree(OUT)
    pairs = [(f, f) for f in FILES] + list(EXAMPLES.items())
    for src, dst in pairs:
        s, d = HOME / src, OUT / dst
        if not s.exists():
            print(f"skip (missing): {src}")
            continue
        d.parent.mkdir(parents=True, exist_ok=True)
        d.write_text(scrub(s.read_text(), vals))
        if os.access(s, os.X_OK):
            d.chmod(0o755)
    (OUT / "fleet/repos.example.yaml").write_text(REPOS_EXAMPLE)
    leaks = [str(p.relative_to(OUT)) for p in OUT.rglob("*") if p.is_file()
             and any(v in p.read_text() for v in vals.values())]
    if leaks:
        sys.exit(f"pack: personal values still present in {leaks}")
    org = [f"{p.relative_to(OUT)}: {m.group(0)}" for p in OUT.rglob("*") if p.is_file() and FORBIDDEN
           for m in FORBIDDEN.finditer(p.read_text())]
    if org:
        sys.exit("pack: org-specific text still present:\n  " + "\n  ".join(org))
    print(f"packed {sum(1 for p in OUT.rglob('*') if p.is_file())} files into {OUT}")


if __name__ == "__main__":
    main()
