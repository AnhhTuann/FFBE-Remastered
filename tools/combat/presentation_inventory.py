"""Read local catalogs only. Emit aggregates without source payloads."""
import json
import sqlite3
import re
from collections import Counter
from pathlib import Path

ROOT = Path("content-local")


def has_frame(value):
    if isinstance(value, list):
        return any(map(has_frame, value))
    return type(value) is int and value >= 0


def inventory():
    db = sqlite3.connect("file:content-local/inventory/inventory.db?mode=ro", uri=True)
    images = db.execute("""select provider, revision, rel_path, content_type,
        rights_status, sha256 from files where category='ui-effects'""").fetchall()
    assert all("blocked" in row[4] for row in images)
    categories = Counter(dict.fromkeys(
        "physical magic elemental healing buff debuff status protection barrier projectile impact battlefield special".split(), 0))
    frames = Counter()
    ids = set()
    records = 0
    for line in (ROOT / "combat/engine/CombatAbility.jsonl").open():
        row = json.loads(line)
        records += 1
        ids.add(row["id"])
        fields = row["native_fields"]
        tags = {tag for op in row.get("decoder", {}).get("effects", {}).get("effects", [])
                for tag in op.get("semantics", [])}
        kind = str(fields.get("attack_type")).lower()
        for category, match in {
            "physical": kind == "physical", "magic": kind in ("magic", "magical"),
            "elemental": bool(fields.get("element_inflict") or fields.get("elements")),
            "special": row["combat"]["kind"] == "active",
            "healing": "base heal" in tags, "buff": "buff turns" in tags,
            "debuff": "debuff turns" in tags, "status": "inflict ailments%" in tags,
            "barrier": "barrier hp" in tags, "protection": "damage mitigation%" in tags
        }.items():
            categories[category] += int(match)
        for key in ("attack_frames", "effect_frames"):
            frames[key] += int(has_frame(fields.get(key)))
    audio = [json.loads(line) for line in (ROOT / "audio/catalog/acb_streams.jsonl").open()]
    director = Path("game/v2/battle/presentation/battle_audio_director.gd").read_text()
    cues = re.findall(r': "((?:se_|bgm_)[^"]+)"', director.split("const CUES :=")[1].split("}")[0])
    from tools.combat.presentation import Registry, CATALOG
    items = list(Registry.load().inspect())
    bindings = json.loads(CATALOG.read_text())["bindings"]
    fixtures = dict(records=len(items), classified=Counter(i.category for i in items),
                    unique_ids=len({i.effect_id for i in items}), usable=sum(not i.gap() for i in items),
                    missing=sum(i.gap() == "missing asset" for i in items),
                    bindings=len(bindings), references=sum(len(b["effects"]) for b in bindings))
    return dict(fixtures=fixtures, director_cues=len(cues), unique_cues=len(set(cues)), abilities=records, unique_abilities=len(ids), hints=categories,
                frame_metadata=frames, streams=len(audio),
                named_streams=sum(bool(a.get("stream_name")) for a in audio),
                images=len(images), blocked=len(images),
                unique_paths=len({r[:3] for r in images}),
                unique_hashes=len({r[-1] for r in images if r[-1]}),
                formats=Counter(r[3] for r in images),
                unknown_formats=sum(r[3] != "png" for r in images),
                verified_visual_ids=0, verified_visual_bindings=0,
                linked_audio=0, usable_source_assets=0, missing_source_files=None)


if __name__ == "__main__":
    print(json.dumps(inventory(), indent=2, sort_keys=True))
