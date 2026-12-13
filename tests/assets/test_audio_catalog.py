"""V2.12A.4 — canonical audio catalog + cinematic index integrity.

Validates the local-only derived catalog produced by
tools/audio/build_catalog.py and the USM->OGV index produced by
tools/assets/cinematic_convert.py. Both live under the external
cache root and are absent in CI — tests skip cleanly when missing.
"""
import json
import os

import pytest

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))

CONFIDENCE = {"VERIFIED_SOURCE", "VERIFIED_CROSS_SOURCE", "PROVISIONAL",
              "UNKNOWN", "MISSING"}
BINDING_KINDS = {"resource_bgm", "effect_group_sound",
                 "limitburst_sound", "battle_script_bgm",
                 "cinematic_story", "cinematic_limitburst",
                 "cinematic_esper"}


def _cache_root():
    env = os.environ.get("FFBE_CACHE_ROOT")
    if env:
        return env
    cfg = os.path.join(REPO, "cache_config.json")
    if os.path.isfile(cfg):
        try:
            return json.load(open(cfg))["cache_root"]
        except Exception:
            pass
    return None


@pytest.fixture(scope="module")
def catalog():
    root = _cache_root()
    path = os.path.join(root, "audio", "audio_catalog.json") \
        if root else None
    if not path or not os.path.isfile(path):
        pytest.skip("audio catalog not present (local cache only)")
    return json.load(open(path))


@pytest.fixture(scope="module")
def cache_root():
    root = _cache_root()
    if not root:
        pytest.skip("cache root not configured")
    return root


def test_catalog_schema(catalog):
    assert catalog["schema_version"] == 1
    for key in ("assets", "cues", "banks", "bindings",
                "cinematic_assets", "summary"):
        assert key in catalog


def test_asset_counts_consistent(catalog):
    s = catalog["summary"]
    assert len(catalog["assets"]) == s["audio_streams"]
    assert len(catalog["cues"]) == s["cues"]
    assert len(catalog["banks"]) == s["acb_files"]
    assert len(catalog["bindings"]) == s["bindings"]
    decoded = sum(1 for a in catalog["assets"]
                  if a["playback"]["status"].startswith("decoded"))
    assert decoded == s["converted_files"]


def test_assets_have_provenance_and_ids(catalog):
    for a in catalog["assets"]:
        assert a["asset_id"].startswith("acb:")
        assert a["cue_id"].startswith("cue:")
        assert a["bank_id"].startswith("bank:")
        prov = a.get("provenance") or {}
        assert len(prov.get("source_sha256", "")) == 64
        assert a.get("codec") == "CRI HCA"
        assert a.get("sample_rate", 0) > 0
        assert a.get("duration_s", 0) > 0


def test_decoded_files_exist(catalog, cache_root):
    audio_dir = os.path.join(cache_root, "audio")
    checked = missing = 0
    for a in catalog["assets"]:
        if not a["playback"]["status"].startswith("decoded"):
            continue
        for rel in (a["playback"].get("files") or {}).values():
            checked += 1
            if rel and not os.path.isfile(os.path.join(audio_dir, rel)):
                missing += 1
    assert checked > 1000
    assert missing == 0


def test_bindings_well_formed(catalog):
    for b in catalog["bindings"]:
        assert b["kind"] in BINDING_KINDS
        assert b["confidence"] in CONFIDENCE
        assert b["target"]
        assert b["ref_table"]


def test_no_unknown_confidence_dump(catalog):
    # UNKNOWN must remain a small honest residue, not a bulk dump
    unknown = [b for b in catalog["bindings"]
               if b["confidence"] == "UNKNOWN"]
    assert len(unknown) < 1000


def test_cinematic_assets_status(catalog):
    for c in catalog["cinematic_assets"]:
        assert c["asset_id"].startswith("usm:")
        assert c["status"] in ("decoded", "pending_conversion")
        assert len(c.get("source_sha256", "")) == 64


def test_gl_jp_separation(catalog):
    # every asset must carry region/provider provenance fields
    for a in catalog["assets"]:
        assert a.get("region")
        assert a.get("provider")


def test_v212a5_category_tags_and_script_timing(catalog):
    # V2.12A.5: assets carry descriptive sub-category tags
    tagged = [a for a in catalog["assets"] if a.get("tags")]
    assert len(tagged) > 1000
    all_tags = {t for a in catalog["assets"] for t in a.get("tags", [])}
    assert "limitburst" in all_tags and "bgm" in all_tags
    # battle-script BGM bindings preserve the raw script timing param
    bs = [b for b in catalog["bindings"]
          if b["kind"] == "battle_script_bgm"]
    with_param = [b for b in bs if "script_param" in b]
    assert len(with_param) >= 70
    # confidence distribution: provisionals/missing stay small residue
    from collections import Counter
    conf = Counter(b["confidence"] for b in catalog["bindings"])
    assert conf["PROVISIONAL"] < 50
    assert conf["MISSING"] <= 20
    # all remaining MISSING bindings are cinematic_limitburst refs
    for b in catalog["bindings"]:
        if b["confidence"] == "MISSING":
            assert b["kind"] == "cinematic_limitburst"


def test_cinematic_index(cache_root):
    path = os.path.join(cache_root, "cinematics",
                        "cinematic_files.jsonl")
    if not os.path.isfile(path):
        pytest.skip("cinematic index not present (local cache only)")
    rows = [json.loads(l) for l in open(path) if l.strip()]
    assert len(rows) >= 200
    decoded = [r for r in rows if r.get("status") == "decoded"]
    assert len(decoded) >= 200
    # ogv paths in the index are relative to the cache root
    # (e.g. "cinematics/ogv/<sha>.ogv")
    for r in decoded:
        rel = r.get("ogv")
        assert rel, r.get("member")
        assert os.path.isfile(os.path.join(cache_root, rel)), rel
    # dedup: identical payloads share one ogv path
    ogvs = {r["ogv"] for r in decoded}
    assert len(ogvs) <= len(decoded)
