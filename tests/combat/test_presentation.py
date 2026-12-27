import json
import random

import pytest

from tools.combat.presentation import CATALOG, Event, Registry, TRIGGERS


def catalog():
    return json.loads(CATALOG.read_text())


def test_catalog():
    registry = Registry.load()
    items = list(registry.inspect())
    assert len(items) == 32 and all(item.gap() is None for item in items)
    assert list(registry.inspect("Fir", "fire", "AUTHORIZED")) == [items[2], items[14]]
    assert not list(registry.inspect(authorization="BLOCKED"))


@pytest.mark.parametrize("patch", [
    {"duration_ticks": True}, {"impact_ticks": [12]}, {"pivot": [-1, 0]},
    {"category": "bad"}, {"confidence": "AUTHORIZED"}, {"authorization_status": "verified"},
    {"effect_id": "synthetic_fire"},
])
def test_invalid(patch):
    data = catalog()
    data["effects"][0].update(patch)
    with pytest.raises(ValueError):
        Registry(data)


@pytest.mark.parametrize("patch,reason", [
    ({"authorization_status": "BLOCKED"}, "blocked"),
    ({"authorization_status": "UNKNOWN"}, "blocked"),
    ({"source_provider": "external"}, "blocked"),
    ({"asset_reference": "../../file"}, "missing asset"),
    ({"audio_cue": "external"}, "unsupported dependency"),
    ({"effect_id": "removed"}, "missing effect"),
])
def test_fail_closed(patch, reason):
    data = catalog()
    data["effects"][2].update(patch)
    cue, = Registry(data).resolve("synthetic_fire_burst", Event(1, 2, 3, 4, "ON_EACH_HIT", 0))
    assert cue.gap == reason and cue.stroke is None


def test_projection():
    state = dict(action_id=2, actor_uid=3, target_uid=5, tick=8,
                 trigger="ON_EACH_HIT", hit_index=1, source_frame=11)
    before = state.copy()
    rng = random.getstate()
    registry = Registry.load()
    event = Event(**state)
    cues = registry.resolve("synthetic_fire_burst", event)
    assert cues == registry.resolve("synthetic_fire_burst", event)
    assert len(cues) == 1 and cues[0].stroke and cues[0].event == event
    assert registry.resolve("unknown", event) == ()
    assert state == before and random.getstate() == rng
    assert {r["trigger"] for b in catalog()["bindings"] for r in b["effects"]} == set(TRIGGERS)


def test_trigger_and_clock():
    data = catalog()
    data["bindings"][0]["effects"][0]["trigger"] = "DAMAGE"
    with pytest.raises(ValueError):
        Registry(data)
    with pytest.raises(ValueError):
        Event(1, 2, 3, -1, "ACTION_START")
    with pytest.raises(ValueError):
        Event(1, 2, 3, 4, "ON_FIRST_HIT", 1)


def test_runtime_export():
    import hashlib
    from tools.combat.vfx_pack import OUT, export
    data = json.loads(export())
    packed = (OUT / "spark.json").read_bytes()
    assert hashlib.sha256(packed).hexdigest() in (OUT / "digest.gd").read_text()
    deployed = json.loads(packed)
    for key in ("bindings", "effects", "page"):
        assert data[key] == deployed[key]
    assert len(data["effects"]) == 22


def test_runtime_projection(tmp_path):
    import shutil
    import subprocess
    from pathlib import Path

    if not shutil.which("godot"):
        pytest.skip("Requires Godot")
    # Isolate the pure registry from project autoloads and all local assets.
    dst = tmp_path / "v2/battle/vfx"
    shutil.copytree(Path("game/v2/battle/vfx"), dst)
    (tmp_path / "project.godot").write_text("config_version=5\n")
    (tmp_path / "check.gd").write_text('''extends SceneTree
func _init():
    var r = preload("res://v2/battle/vfx/registry.gd").new()
    if not r.load_pack():
        quit(1)
        return
    for key in r.bindings:
        for trigger in %s:
            print("PARITY ",JSON.stringify([key,trigger,r.resolve(key,trigger)]))
    quit()
''' % json.dumps(TRIGGERS))
    output = subprocess.check_output(["godot", "--headless", "--path", tmp_path,
                                      "-s", "res://check.gd"], text=True, timeout=30)
    registry = Registry.load()
    seen = set()
    for line in output.splitlines():
        if line.startswith("PARITY "):
            key, trigger, rows = json.loads(line[7:])
            ev = Event(1, 2, 3, 4, trigger, 0 if trigger.endswith("_HIT") else None)
            assert [(r["effect_id"], r["anchor"]) for r in rows] == [
                (c.effect_id, c.anchor) for c in registry.resolve(key, ev) if not c.gap]
            seen.add((key, trigger))
    assert seen == {(b["ability_id"], t) for b in catalog()["bindings"]
                    if b["ability_id"].startswith("spark/") for t in TRIGGERS}
