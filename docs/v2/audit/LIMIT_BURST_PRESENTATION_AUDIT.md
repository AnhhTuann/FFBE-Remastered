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
