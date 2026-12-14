#!/usr/bin/env python3
"""V2.12B — build the battle data index over the engine-ready profile.

The engine profile stores one canonical record per line in
content-local/combat/engine/Combat*.jsonl (local-only, gitignored).
Godot cannot seek by line number, so this tool emits
content-local/combat/engine/battle_index.json mapping
record id -> {"f": entity file, "o": byte offset, "e": entity}.

The adapter resolves ids lazily: seek to offset, read one line,
JSON-parse. Deterministic, read-only, no record mutation.

Usage: python3 -m tools.combat.build_battle_index
"""

import json
import os
import sys

REPO = os.path.normpath(os.path.join(
    os.path.dirname(__file__), "..", ".."))
ENGINE = os.path.join(REPO, "content-local", "combat", "engine")
OUT = os.path.join(ENGINE, "battle_index.json")
ENTITIES = ("CombatUnit", "CombatUnitForm", "CombatStats",
            "CombatAbility", "CombatPassive", "CombatLimitBurst",
            "CombatEnemy", "CombatEffect", "CombatAIAction",
            "CombatModifier", "CombatChainFamily")


def main():
    index = {}
    per_file = {}
    for ent in ENTITIES:
        path = os.path.join(ENGINE, ent + ".jsonl")
        if not os.path.exists(path):
            continue
        n = 0
        off = 0
        with open(path, "rb") as fh:
            for line in fh:
                try:
                    rid = json.loads(line).get("id")
                except Exception:
                    rid = None
                if rid:
                    # first writer wins: engine files are already
                    # deduplicated, but guard anyway
                    index.setdefault(rid, {
                        "f": ent + ".jsonl", "o": off, "e": ent})
                    n += 1
                off += len(line)
        per_file[ent] = n
    tmp = OUT + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump({"schema": 1, "engine_dir": "engine",
                   "records": index}, fh, separators=(",", ":"))
    os.replace(tmp, OUT)
    print(json.dumps({"index": OUT, "records": len(index),
                      "per_entity": per_file,
                      "bytes": os.path.getsize(OUT)}, indent=1))


if __name__ == "__main__":
    sys.exit(main())
