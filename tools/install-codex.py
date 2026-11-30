#!/usr/bin/env python3
"""Install Codex skills and roles from the rendered, shared Claude fleet files."""
import json
import shutil
import sys
from pathlib import Path

def install(home, force):
    shared = home / ".claude"
    for source in (shared / "skills").glob("fleet*/SKILL.md"):
        if source.parent.name not in {"fleet", "fleet-status", "fleet-manage"}:
            continue
        target = home / ".agents/skills" / source.parent.name / source.name
        if force or not target.exists():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
    for source in (shared / "agents").glob("fleet-*.md"):
        if source.stem.endswith("-strong"):
            continue
        _, header, body = source.read_text().split("---", 2)
        fields = dict(line.split(": ", 1) for line in header.strip().splitlines())
        target = home / ".codex/agents" / (source.stem + ".toml")
        light = fields["model"] == "haiku"
        settings = dict(name=fields["name"], description=fields["description"],
                        model="gpt-6-luna" if light else "gpt-6.2-sol",
                        model_reasoning_effort="low" if light else "medium",
                        developer_instructions=body.strip())
        target.parent.mkdir(parents=True, exist_ok=True)
        def write(path, role):
            if force or not path.exists():
                path.write_text("".join(f"{k} = {json.dumps(v, ensure_ascii=False)}\n" for k, v in role.items()))
        write(target, settings)
        if source.stem in {"fleet-engineer", "fleet-reviewer"}:
            name = source.stem + "-strong"
            strong = dict(settings, name=name, model="gpt-6.2-astra", model_reasoning_effort="high",
                          description="Use only after ticket-scoped model approval. " + settings["description"])
            write(target.with_name(name + ".toml"), strong)

if __name__ == "__main__":
    install(Path.home(), "--force" in sys.argv)
