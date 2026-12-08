# V2.11.2 — CG Limit Burst Cinematic Source Inventory

Tool: `tools/assets/cpk_inventory.py` (new). Data:
`content-local/reports/v2.11.2/lbmovie_inventory.json` (local).

## Coverage

- **118 `*LBMovie*.cpk` containers** across three Elvlin data packs:
  - `data-006/.../sd/unit/` — 39 (Ver1_*)
  - `data-007/.../sd/unit/` — 63 (Ver1/Ver2/Ver3/Ver4_*)
  - `data-008/.../sd/unit/` — 16 (incl. 3 lowercase `LBmovie` names —
    found by filename scan, missed by case-sensitive walk; merged)
- Per container: size, SHA-256, `@UTF` marker count, member filenames,
  extension histogram. All 118 SHA-256 recorded.
- Member payloads per container: typically **1 `.usm` video +
  `.tga` thumbnail(s) + `.wav` voice** (117 usm / 117 tga / 117 wav
  name-refs; one container lists 3 usm). 122 unique `.usm` names —
  segments like `*_kouhan`/`*_zenhan` (latter/first half), `testN.usm`
  variants, named videos (`rain*.usm`, `8thRain.usm`, `faisaris4th.usm`,
  `sopie*.usm`).

## Unit-ID mapping

- 109 unique 9-digit ids extracted from filenames.
- **116/118 containers matched** to manifest subjects via
  master_id/identities (filename-based mapping — NOT confirmed
  gameplay metadata; confidence: high but unverified against in-game
  skill data, which is not yet decoded).
- **Unmatched: unit `100000225` — TWO containers**:
  - `Ver1_LBMovie100000225b_common.cpk` (10.78 MB): `LBA.usm`,
    `LBA_master.0001.tga`, `Lapis_SLB_Ruswel_add_voice.wav`
  - `Ver3_LBMovie100000225_common.cpk` (10.78 MB, identical size):
    `LBA_master.0001.tga`, `LBA_master.0001_0.0000000000001Mbps_ADX_LBA_.usm`,
    `Lapis_SLB_Ruswel_retake.wav`
  - **Identity: Ruswel** (voice filenames). Story/NPC boss — absent
    from the unit sprite catalog, so "unmatched" is expected, not a
    mapping error. The `b` suffix + Ver3 duplicate indicate two
    revisions of the same cinematic (voice add vs retake).

## Crimson Knight Rain coverage

- **No `*LBMovie*1000448*` container exists** in the acquired set.
- This does NOT prove the original game lacked a CKR cinematic —
  only that none is present in this provider snapshot. Combined with
  the source-evidenced intentional 3.03 s invisible sprite window
  (CGG opacity=0) and the separate `limit_atkeff` sprite track, the
  most likely presentation is sprite+effect, possibly with battle
  effects — classified "missing presentation component", V2.13 scope.

## Status / blockers

- CPK TOC uses a variant (big-endian-looking) `@UTF` header — generic
  LE parsing fails; member offsets/sizes NOT recovered. Filename-level
  inventory only. See CONTAINER_FORMAT_RESEARCH.md.
- No USM/WAV payload decoded yet; playback PoC pending decoder.
- 7 standalone `sd/movie/*.cpk` story movies + 757 `.acb` audio
  packages inventoried at category level only (Phase D continues).
