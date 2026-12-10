# V2.11.2 — Limit Burst Presentation & Battle Effect Audit

## Effect-track inventory (manifest-derived, post-repair)

Sprite-domain effect animations (baked clips, `*eff` names):

| Anim pattern | Clips | Subjects |
|--------------|-------|----------|
| `main:limit_atkeff` | 52 | incl. CKR 100044817/100044837, collabs (FF7, FFXI, Xenogears), GL exclusives |
| `main:atkeff` | 10 | Artemios, Ryunan, Edea(BD), Fenrir… |
| `main:atk2_atkeff` | 2 | Ultimate Regina |
| `main:limit_atk_atkeff` | 2 | Grahf variants |
| variant-scoped `limit_atkeff:limit_atkeff` | 1 | King Edgar |

- Only **64/10,692 subjects** carry sprite effect tracks — effect
  animation is the exception, not the rule. For the vast majority of
  units, attack/LB visual effects live OUTSIDE the unit sprite
  pipeline (skill-effect resources inside native containers —
  V2.13 scope).
- CKR `limit_atkeff`: 48 frames, strip page **23703×753** — far beyond
  GPU texture limits (8192px typical). Currently baked as a single
  oversized page; playback works because the viewer samples sub-rects,
  but this is a real texture-size hazard for future runtime use.
  Mitigation needed: page-splitting for effect strips (strip-2 packs
  by width ≤4096 already for NEW bakes — this clip was rebaked under
  strip-2; verify its page layout post-rebake).

## Multi-track presentation model (evidence)

- Naming: `<attack>eff`, `<attack>_atkeff`, `atk2_atkeff`,
  `limit_atk_atkeff` — effect clips are siblings of their attack clip
  within the same variant.
- Timing: independent CGS timelines; no shared clock in source data —
  synchronization is presentation-layer responsibility.
- Layer order/blend: effect parts use same CGG fields (opacity,
  blend_mode, rotate); compositing order vs character sprite is NOT
  evidenced in sprite data — provisional assumption: effects render
  above the character (dev PoC implements this).
- Invisible sprite intervals (379 clips / 258 mid-anim runs) are
  frequently explained by companion effect tracks or intentional
  opacity-0 CGG frames (e.g. CKR 182-tick hold). Classification:
  "missing presentation component" — NOT reconstruction defects.

## Dev-only composite preview (implemented, V2.11.2 phase D)

`asset_viewer.gd`: when a baked clip has a baked companion effect
track, it is loaded into `eff_rect` overlay and played on its own
clock (labelled "approx sync"). Verified by
`v2112_effect_overlay_test.gd` — **12/12 PASS**:

- `unitform:100044837 main:limit_atk` → overlay `main:limit_atkeff`
  (48 frames) activates; `main:idle` clears it; `100044827` (no eff
  track) leaves overlay empty.
- Same strip_sha256 validation as primary clips; multi-page effect
  strips supported via `page` indices.

This is a proof of concept for the missing presentation layer — NOT
the V2.13 battle-effects engine (no timing sync, no blending modes,
no cinematic integration).

## Remaining presentation gaps (V2.13)

- Effect↔sprite timing synchronization (source semantics unknown).
- CG Limit Burst movies (118 CPK/USM — undecoded).
- Battle skill effects outside sprite domain (containers).
- Audio (ACB/WAV) sync.

## Fidelity correction (V2.11.2 owner-feedback pass)

Owner inspection of CKR `unitform:100044837 main:limit_atk` +
`main:limit_atkeff` reported the composite "looks unnatural" —
sword effect appearing suspended in space and misaligned with the
character. Investigation confirmed a REAL defect in the dev viewer
composite (not in baked data):

- **Root cause:** `eff_rect` used `STRETCH_KEEP_ASPECT_CENTERED`
  inside the same rect as the sprite, so each layer was fit
  independently — the effect was centered on the sprite instead of
  being placed in the shared source coordinate space. The effect
  clip's canvas is content-fit (union_bounds 1528×1048 offset
  ~861px left / ~387px up of the sprite's), so centering produced a
  large positional error.
- **Ground truth:** CGS rows for `limit_atkeff` carry x=y=0 and no
  anchor fields — the effect track shares the unit's CGG coordinate
  space exactly like the sprite track (ffbetool treats `*eff` CGS as
  ordinary animation timing rows). The 182-tick invisible sprite
  frame (CGG frame 158, zero parts) is source-faithful: CKR Brave
  Shift transforms into the giant sword, so the sprite is genuinely
  absent while the sword effect plays.
- **Fix:** `cgg.bake_animation` now records `src_min` (placement
  bounds minimum in source coords) in clip metadata; existing baked
  clips were backfilled by `tools/assets/patch_src_anchor.py`
  (861 clips across all 64 effect-owner subjects, 0 errors). The
  viewer positions `eff_rect` manually in the shared source space
  at the sprite's scale (`_update_eff_transform`), clipped by
  `preview_holder`. Clips without `src_min` keep the legacy centered
  approximation. New FX mode toggle (Composite / Sprite / Effect)
  added for diagnostics; it never alters clip data.
- **Verification:** `v2112_effect_overlay_test.gd` extended to
  21/0 checks incl. exact transform math; pixel-proof
  `v2112_ckr_composite_test.gd` 13/0 PASS; local comparison renders
  in `content-local/reports/v2.11.2-fidelity/` (restricted-derived,
  local-only).
- **System-wide scope:** viewer-side defect affected ALL 64
  effect-owner subjects equally; baked strips were already correct.
  No CKR-specific workaround; no source data modified.

## Final composite validation pass (V2.11.2 release hardening)

Owner follow-up observations on the CKR composite were investigated
against source data — all are explained by source-faithful content +
viewer presentation, not data defects:

- **"Extremely large character frames":** CKR's `atk`/`limit_atk`
  union_bounds (280×249 / 229×231) are genuinely larger than `idle`
  (136×92) because union covers the whole animation's movement
  extent. Per-clip fit-to-union makes the SAME character appear at
  different sizes across animations — a viewer scaling artifact, not
  source error. `View: Native Scale` mode anchors on the baked pivot
  at fixed source-px scale so character size is constant across anims.
- **"Sword effects beyond viewport / clipping":** the effect track's
  source-space extent (union 1528×1048, offset ~(-861,-387) from the
  sprite) is a battlefield-wide slash — larger than any preview pane.
  `View: Fit Composite` computes the STABLE union of sprite+effect
  `union_bounds` (all-frames opaque union, never per-frame) and fits
  it entirely; `preview_holder.clip_contents` bounds the rest.
- **"Abrupt large/small frame changes":** per-clip aspect-fit scale
  jumps between animations (each clip's union differs). Native Scale
  + Fit Composite eliminate this; Fit Sprite remains for convenience.
- **Viewer diagnostics added:** view modes (Fit Sprite / Fit
  Composite / Native Scale), wheel zoom + drag pan (manual modes),
  shared source-origin (0,0) marker (requires src_min), FX layer
  toggle, loop/one-shot, speed, frame step — all display-only.
- **Timeline:** effect track now shares the sprite's master clock
  (`eff_time = anim_time`, own delays preserved). Audit of all 61
  sprite↔effect pairs: median duration delta 0.10s, max 5.32s
  (effects shorter — previously looped mid-animation, now clamp on
  last frame). 5 pairs have longer effects (tail freezes on
  one-shot end — cosmetic, dev preview only). Exact battle-context
  sync (effect start offsets, target-relative placement) remains a
  V2.13 dependency — CGS carries no such fields.
- **Fallback audit:** 861/861 effect-owner clips carry src_min;
  strip_sha256 re-verified unchanged after backfill; new bakes emit
  src_min automatically. Viewer labels clips `[no src_min]` and
  `APPROX-NO-SRC_MIN` explicitly — approx rendering is never
  presented as verified.
- **Test isolation:** `bake_regression_test.gd` + `asset_manager_test.gd`
  now fail closed when the effective cache dir overlaps production
  roots (config.json content_root / content-local/viewer), default to
  `/tmp` viewer dirs, clear inherited `FFBE_CACHE_ROOT`, and mirror
  `fixture_manifest.json` via symlink so manifest rebuilds are seen.
  Structural coverage: `tests/assets/test_cache_isolation.py`.
  SSD fixture clips verified intact after the earlier incident.
