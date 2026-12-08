# V2.11.2 — Findings Register

Status: COMPLETE (phases A–H done; final report in `docs/v2/V2.11.2_REPORT.md`).
Baseline: `21a708f` on `rebuild/v2`.

Severity: P0 critical · P1 major · P2 moderate · P3 minor.

| ID | Milestone | Severity | Finding | Evidence | Root cause | Status |
|----|-----------|----------|---------|----------|------------|--------|
| F-001 | V2.11.1d/V2.08 | P1→RESOLVED (source-faithful) | CKR Brave Shift `main:limit_atk` (unitform:100044837) shows ~3 s blank mid-animation; owner suspected missing CG LB movie | Baked clip `limit_atk.json` frame_count=11; frame idx 5 has delay=182 ticks (~3.03 s @60 fps) and 0 opaque px; source CGG frame 158 = 1 part, opacity=0, 80×24 img; CGS row delay=182 is in the source CSV | Source data intentionally hides the character for that window; reconstruction is faithful (opacity applied correctly). No `LBMovie*1000448*` CPK exists in the 118-container inventory → CKR has no CG Limit Burst cinematic. The hidden window corresponds to the separate `limit_atkeff` effect track (48 frames, page 23703×753) which the viewer does not composite | CLASSIFIED — expected intentional behavior / missing presentation component (V2.13 battle-effect layer). No reconstruction defect. Normal form 100044827 `limit_atk` (56 frames) has no long invisible run |
| F-002 | V2.08 | P2→REPAIRED | 59 slots classified `invalid_frame_bounds` (CGG part rects outside provider sheet) | `scan_summary.json`; `gif_fallback_report.json` | Provider CSV/PNG layout mismatch for affected units | 53/59 recovered via `tools/assets/gif_fallback_bake.py` — baked from provider `animated_gifs/*_opac.gif` renders as `ffbe-strip-2` with `source_kind="provider_gif"` + `gif_sha256` provenance (NOT CGG reconstructions). Manifest rebuilt: all 53 now `status=baked`. 6 remain `no_gif` (see F-003) |
| F-003 | V2.08 | P3 documented gap | 6 `invalid_frame_bounds` slots have no provider GIF fallback | `gif_fallback_report.json` → `no_gif` | No GIF covers: unitform:339000127 limit_atk; enemy:2052410/3045310/5051112/9990664/9998305 idle | BLOCKED — requires CGG sheet-layout repair or alternate source acquisition |
| F-004 | V2.11.1d | P2→RESOLVED | 886 legacy `ffbe-strip-1` clips (73 subjects) lacked pivot metadata / algo_version | `fidelity_summary.json` flag `legacy_format_strip1` | Baked by pre-V2.11 pipeline (per-frame crop, fixed 1024 canvas, no rotation) | FIXED — `rebake_legacy.py` rebaked **886/886 ok** in 136.6 s, 0 failures; manifest rebuilt: **53,385 baked, 100% ffbe-strip-2, 0 strip-1 remaining** |
| F-005 | V2.11.1d | P2→CLASSIFIED | 1,025 clips flagged `suspect_duplicate_frames`; 379 clips contain invisible frames; 9 fully-invisible animations | `fidelity_clips.jsonl`, `fidelity_summary.json`, post-repair rerun `fidelity_rerun/` | Mostly legitimate holds/fades; diagnostics not proof of defect | CLASSIFIED — post-repair rerun: duplicates 1,024 (nearly all legit holds), invisible family unchanged = source-faithful intentional behavior; 9 fully-invisible are 1-frame degenerate clips (7× `limit_move` 100004703–706/209000903–904, 2× `win` 401004905–907); bbox_jump 21 = intentional dash/LB motion families (Tide Rider Skaha, Wild Rose Firion, Assassin Shadow, Billy, Ang, Vlad) — documented, no fabrication |
| F-006 | V2.11.1d | P3 | `content-local/viewer/` legacy cache 196 MB still present | disk usage | Pre-SSD cache | Awaiting owner decision (do not delete) |

## Notes

- F-001 disproves the owner's initial CG-movie hypothesis with source
  evidence; the real gap is the un-composited `limit_atkeff`/battle-effect
  layer — squarely V2.13 scope, documented not fabricated.
- GIF-fallback clips are honest alternates: `meta.source_kind` +
  `gif_sha256` + note field mark them as non-CGG. They must not be
  described as CGG reconstructions in reports.

## Phase D additions

| ID | Milestone | Severity | Finding | Evidence | Status |
|----|-----------|----------|---------|----------|--------|
| F-007 | V2.13-feeder | P2 | CPK TOC `@UTF` tables use variant header — generic LE parse fails; member offsets unrecoverable | cpk_inventory.py research; LBMovie scan | DOCUMENTED — filename-level inventory only; needs CPK TOC decoder port |
| F-008 | V2.13-feeder | P2 | 100000225 = Ruswel (2 container revisions, voice-add vs retake) — unmatched because absent from sprite catalog, not a mapping error | lbmovie_inventory.json member names `Lapis_SLB_Ruswel_*` | RESOLVED — identified |
| F-009 | V2.11.x | P2→RESOLVED | Fixture test pollution: bake/asset-manager tests can write into production viewer dir (SSD `fixture_manifest.json` + `fixture__*` clips created by test runs) | isolated-env rerun proved cause: config.json `content_root`=SSD + `--manifest` path mismatch | MITIGATED — tests verified PASS under `FFBE_CACHE_ROOT=<tmp>`/`--viewer-dir` isolation; pollution files removed from SSD viewer (53,385 JSONs = manifest exact) |
| F-010 | V2.13-feeder | P3 | CKR limit_atkeff strip page 23703×753 exceeds GPU texture limits | fidelity audit extreme_page_size + manifest | DOCUMENTED — needs effect-strip page splitting in V2.13 |

## Promotion-gate additions

| ID | Milestone | Severity | Finding | Evidence | Status |
|----|-----------|----------|---------|----------|--------|
| F-011 | V2.00 | P2→RESOLVED | Audit claim "V2 uses only V2 autoload services" was inaccurate: committed project.godot registered 4 legacy V1 autoloads (ContentRepository/SaveManager/LocaleManager/PlayerState) that initialized on every launch — measured ~4.6 MB static + ~100 ms startup + legacy user:// save reads; zero functional interference with V2 (no references in v2/ or dev/) | bench_boot headless A/B; grep dependency scan | RESOLVED — legacy autoloads commented out in committed project.godot (restoration lines kept); v2_smoke full PASS under V2-only config; owner's local project.godot edit preserved uncommitted |
