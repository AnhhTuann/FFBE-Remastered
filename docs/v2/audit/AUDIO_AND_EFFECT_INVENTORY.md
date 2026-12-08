# V2.11.2 — Audio & Effect Resource Inventory

## Audio assets (category-level, extraction pending)

| Resource | Count | Size | Status |
|----------|-------|------|--------|
| `.acb` (CRI audio cue tables) | 757 | ~2.26 GB | inventoried; semantic decode BLOCKED (CRI format tooling absent) |
| `.awb` standalone | 0 found in extracted tree | — | wave data likely inside ACB-linked packs or unextracted archives |
| `.wav` inside LBMovie CPKs | ~117 refs | — | plain PCM, usable post-extraction (cinematic voice: e.g. `Lapis_SLB_Ruswel_*.wav`) |
| `.usm` cinematic audio | embedded | — | USM carries its own audio stream; undecoded |

- ACB/HCA/ADX decode requires CRI middleware tooling — same blocker
  class as CPK TOC / USM video. Documented, not attempted.
- No audio playback implemented; V2.13+ scope.

## Battle/screen effects (sprite domain — DONE above)

See LIMIT_BURST_PRESENTATION_AUDIT.md: 64 subjects with `*eff`
sprite tracks; dev composite overlay PoC implemented + tested.

## Effects inside native containers (NOT yet inventoried per-file)

- Skill/battle effect resources presumed inside the 7,544 CPKs
  (event2/SPR8, battle, magic directories seen in inventory paths).
- Per-file effect inventory requires CPK TOC decode — BLOCKED on the
  same @UTF variant issue documented in CONTAINER_FORMAT_RESEARCH.md.
- Category-level distribution exists in `content-local/inventory/
  inventory.db` (e.g. `ui-effects` 46, `world-assets` 33,
  `static-cpk_extract` 4,763 already-extracted members).

## Next bounded steps (V2.13 feeders)

1. Fix CPK @UTF variant parsing → full member tables (names+offsets).
2. Extract ONE representative LBMovie CPK member set → USM decode PoC.
3. Map ACB cue names → BGM/SE/voice classification.
4. Composite-preview timing research (compare eff vs attack CGS).
