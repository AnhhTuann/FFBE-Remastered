"""V2.12A.6 — storage audit utility classification rules."""
import os
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO, "tools", "assets"))

from storage_audit import classify  # noqa: E402


def test_original_source_classification():
    p = "/x/FFBE-Data/archives/elvlin/39/data-001.zip"
    assert classify(p) == "original_source"
    p2 = "/x/FFBE-Data/extracted/elvlin/39/data-001/native/a.cpk"
    assert classify(p2) == "original_source"


def test_regenerable_intermediate_classification():
    # stray decode WAVs inside the extracted source tree
    p = "/x/FFBE-Data/extracted/elvlin/39/data-009/native/" \
        "common_lang/sound/bgm/android/Ver1_x.acb.wav"
    assert classify(p) == "regenerable_intermediate"
    # extracted USM staging duplicates of CPK members
    p2 = "/x/FFBE-Data/extracted/ffbe-cinematics/lb_cinematic/x.usm"
    assert classify(p2) == "regenerable_intermediate"


def test_required_runtime_protected():
    for p in (
        "/x/FFBE-Remastered-Cache/viewer/baked/enemy__1/x.png",
        "/x/FFBE-Remastered-Cache/audio/ogg/bank/x.ogg",
        "/x/FFBE-Remastered-Cache/cinematics/ogv/deadbeef.ogv",
    ):
        assert classify(p) == "required_runtime", p


def test_audio_acb_not_flagged_regenerable():
    # original .acb banks must stay original_source, never intermediates
    p = "/x/FFBE-Data/extracted/elvlin/39/data-009/native/" \
        "common_lang/sound/bgm/android/Ver1_x.acb"
    assert classify(p) == "original_source"
