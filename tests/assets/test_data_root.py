"""Fail-closed tests for the migrated FFBE data root (V2.12 storage).

Simulates mounted/unmounted external volumes and wrong mount identity
without touching real SSDs or the repository's content-local dirs.
"""
import json
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "tools"))
from assets import storage  # noqa: E402


@pytest.fixture
def env(tmp_path, monkeypatch):
    "-> isolated storage config + fake external volume layout."""
    ext = tmp_path / "FFBE-Data"
    (ext / "archives" / "prov" / "rev1").mkdir(parents=True)
    (ext / "extracted" / "prov" / "rev1").mkdir(parents=True)
    cl = tmp_path / "content-local"
    cl.mkdir()
    cfg = tmp_path / "cache_config.json"
    monkeypatch.setattr(storage, "CONFIG_PATH", str(cfg))
    monkeypatch.setattr(storage, "DEFAULT_ROOT", str(cl))
    monkeypatch.delenv("FFBE_DATA_ROOT", raising=False)
    monkeypatch.delenv("FFBE_CACHE_ROOT", raising=False)
    monkeypatch.delenv("FFBE_VIEWER_DIR", raising=False)
    # Pretend the FFBE-Data dir lives on a removable volume "/fake/vol";
    # content-local itself stays "internal" (no volume root).
    monkeypatch.setattr(
        storage, "_external_volume_root",
        lambda p: "/fake/vol" if str(p).startswith(str(ext)) else None)
    state = {"mounted": True, "uuid": "UUID-EXT-1"}
    monkeypatch.setattr(
        storage.os.path, "ismount", lambda p: state["mounted"] and p == "/fake/vol")
    monkeypatch.setattr(storage, "_volume_uuid", lambda p: state["uuid"])
    return {"ext": ext, "cl": cl, "cfg": cfg, "state": state}


def _write_cfg(env, **kw):
    env["cfg"].write_text(json.dumps(kw))


def test_data_root_default_internal(env):
    assert storage.data_root() == str(env["cl"])


def test_data_root_external_verified(env):
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    assert storage.data_root() == str(env["ext"])


def test_data_root_rejects_unmounted_volume(env):
    """Disconnected SSD: mounted check fails -> no internal fallback."""
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    env["state"]["mounted"] = False
    with pytest.raises(storage.CacheUnavailable):
        storage.data_root()


def test_data_root_rejects_wrong_uuid(env):
    """Different filesystem mounted at the same path -> reject."""
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-OTHER")
    with pytest.raises(storage.CacheUnavailable):
        storage.data_root()


def test_data_root_uuid_undetermined_rejects(env):
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    storage._volume_uuid = lambda p: None  # noqa: keep monkeypatch style simple
    env["state"]["uuid"] = None
    with pytest.raises(storage.CacheUnavailable):
        storage.data_root()


def test_data_dir_resolves_symlink_to_external(env):
    """content-local/archives symlink -> verified external real path."""
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    os.symlink(str(env["ext"] / "archives"), str(env["cl"] / "archives"))
    os.symlink(str(env["ext"] / "extracted"), str(env["cl"] / "extracted"))
    assert storage.data_dir("archives", "prov", "rev1") == str(
        env["ext"] / "archives" / "prov" / "rev1")


def test_data_layout_ok_with_symlinks(env):
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    os.symlink(str(env["ext"] / "archives"), str(env["cl"] / "archives"))
    os.symlink(str(env["ext"] / "extracted"), str(env["cl"] / "extracted"))
    report = storage.verify_data_layout()
    assert report["external"] is True
    assert report["links"]["archives"].endswith("archives")


def test_data_layout_rejects_internal_real_dirs(env):
    """Real directories on internal SSD while external configured -> fail."""
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    (env["cl"] / "archives").mkdir()
    (env["cl"] / "extracted").mkdir()
    with pytest.raises(storage.CacheUnavailable):
        storage.verify_data_layout()


def test_data_layout_rejects_wrong_symlink_target(env):
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    other = env["cl"] / "other-archives"
    other.mkdir()
    os.symlink(str(other), str(env["cl"] / "archives"))
    os.symlink(str(env["ext"] / "extracted"), str(env["cl"] / "extracted"))
    with pytest.raises(storage.CacheUnavailable):
        storage.verify_data_layout()


def test_data_layout_rejects_dangling_symlink(env):
    _write_cfg(env, data_root=str(env["ext"]), data_uuid="UUID-EXT-1")
    env["state"]["mounted"] = False  # SSD pulled after links created
    os.symlink(str(env["ext"] / "archives"), str(env["cl"] / "archives"))
    os.symlink(str(env["ext"] / "extracted"), str(env["cl"] / "extracted"))
    with pytest.raises(storage.CacheUnavailable):
        storage.verify_data_layout()


def test_data_layout_internal_mode_noop(env):
    """No external data_root configured -> legacy mode, no enforcement."""
    report = storage.verify_data_layout()
    assert report["external"] is False


def test_data_root_env_override_unmounted(tmp_path, monkeypatch):
    monkeypatch.setenv("FFBE_DATA_ROOT", "/run/media/tuan/__definitely_not_mounted__/x")
    monkeypatch.setattr(storage, "CONFIG_PATH", str(tmp_path / "none.json"))
    with pytest.raises(storage.CacheUnavailable):
        storage.data_root()
