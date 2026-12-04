# Asset Viewer & Animation Preview — V2.08 Acceptance Spec

Purpose: owner visual acceptance checkpoint using acquired assets —
does NOT wait for battle engine.

## Required features

- Character/form selector: unit → form/variant list (GL/JP/CUSTOM
  labeled).
- Region selector: GL / JP / CUSTOM filter.
- Sprite sheet preview: full sheet + per-frame grid overlay.
- Illustration & icon preview.
- Animation playback: idle, attack, magic, damage, victory, LB
  (when metadata supports); play/pause/speed/loop.
- Frame-by-frame inspection: step forward/back, frame index readout.
- Pixel-perfect zoom: integer scales 1×–8×, nearest-neighbor only.
- Monster preview (F_MONSTER_DICTIONARY-backed).
- Vision Card preview (F_VISION_CARD_*).
- Battle background preview (battle-backgrounds category).
- Missing-asset & format diagnostics panel: lists unresolved
  references (154 frame_bounds CSVs, CPK/ACB/USM undecoded) with
  reason codes — never silent blanks.

## Rights constraint

- Viewer runs on LOCAL content-local data only; nothing ships in
  public Git or remote backup. Godot project may contain only
  project-owned synthetic fixtures until rights gate passes.
- Viewer itself is a dev tool; export builds exclude it.

## Acceptance criteria (V2.08 gate)

- [ ] Select any evidenced unit → correct region assets load.
- [ ] All 6 animation types playable where data exists.
- [ ] Frame stepping + zoom verified on ≥3 units manually.
- [ ] Diagnostics panel reports unresolved assets accurately.
- [ ] No protected asset committed to Git (scan gate).

---

## PC Landscape requirement (owner-mandated, V2.08)

The Asset Viewer is a **desktop landscape** tool: 16:9, 1920×1080 reference resolution, minimum 1280×720, three-panel horizontal layout (library / preview / details), keyboard+mouse and controller-ready, windowed+fullscreen, pixel-perfect nearest-neighbor. No portrait or mobile UI structure. Same requirement applies to all future game screens (UI-PL01..UI-PL07).

## V2.08 implementation notes

- Scene: `game/dev/asset_viewer/asset_viewer.tscn` (dev-only, excluded from export presets via `dev/*` filter).
- Launch: `tools/assets/launch_viewer.sh` (writes `config.json` content root, builds manifest if missing).
- Data: `content-local/viewer/manifest.json` + `baked/<subject>/<variant>/<anim>.{png,json}` strips produced by `tools/assets/cgg.py` + `build_viewer.py` from DaddyRaegen `unit_cgg_*`/`monster_cgg_*`/`vc_cgg_*` frame tables and `*_cgs_*` timing CSVs.
- Modes: real third-party preview is local-research only (rights BLOCKED); synthetic-fixture mode is covered by `tests/assets/test_asset_pipeline.py`.
