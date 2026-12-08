# V2.11.2 — Remaining Gaps & Blocked Items

Snapshot at phase C (in progress). Local evidence under
`content-local/reports/v2.11.2/`.

## Animation reconstruction gaps

| Gap | Count | Status |
|-----|-------|--------|
| Queue `failed` (unrecoverable) | 27 | Documented: 21× zero-delay-only CGS (208000404–427 family), 4× empty-CGG (`100024605/606/607 jump`, `212002217 dead`), 2× source frame-bound violations (`401001105/106 win_before`) — no clamp/fabrication per policy |
| `invalid_frame_bounds` scan slots | 59 → **6 remaining** | 53 recovered via provider-GIF fallback (`source_kind=provider_gif`); 6 `no_gif`: unitform:339000127 `limit_atk`; enemy:2052410, 3045310, 5051112, 9990664, 9998305 `idle` — BLOCKED pending CGG sheet-layout repair or new source |
| `ready_but_not_reconstructed` | 31 (post-rebake manifest) | Includes the 6 no_gif slots + others; selective requeue decision pending (phase C/F) |
| `missing_cgg` | 15 | Source absence — documented |
| `missing_cgs` (no timing data) | 73,776 | Expected: not every unit ships every anim; not defects |
| Legacy strip-1 clips | **0 remaining** | 886/886 rebaked to ffbe-strip-2 (`rebake_legacy_report.json`); manifest: 53,385 baked all strip-2 |
| Fully-invisible 1-frame clips | 9 | Source-degenerate; per-clip classification pending |

## Presentation-layer gaps (V2.13 scope, documented not built)

- `limit_atkeff` / `atkeff` effect tracks are separate clips; nothing
  composites them with `limit_atk`/`atk` during playback (F-001).
- 118 `LBMovie*` CPK containers inventoried (112 unit ids, 111 matched);
  USM/ACB/CPK semantic decode NOT done — cinematic playback unproven.
- Unmatched LBMovie id `100000225` — investigation pending (phase D/§10).
- Battle effects, particles, screen overlays: inside native containers,
  not yet extracted (phase D/§12).

## Cache/storage

- SSD cache `/run/media/tuan/New Volume/FFBE-Remastered-Cache` — verify
  free space ≥20 GiB reserve before/after rebake batches.
- Legacy `content-local/viewer/` 196 MB — owner decision pending.
- `.backup-work/` excluded from git; restricted assets stay local.

## Test-quality gaps (phase F pending)

- Requirement→test traceability matrix not yet produced.
- Rendered visual QA ≥100 subjects @3 resolutions not yet run for
  V2.11.2 (V2.11.1d covered 40 subjects).

## Phase F/G closure snapshot

- 31 `ready` slots fully reconciled: 25 = documented unrecoverable
  source failures (Zell 208000404–427 family ×21, Aria jump ×3,
  Gabranth dead ×1) + 6 `no_gif` (339000127 limit_atk; enemies
  2052410/3045310/5051112/9990664/9998305 idle).
- `missing_cgg` 15 = single subject `enemy:9990250` — ALL 15 anim
  slots lack CGG frame data (source absence).
- Fidelity re-audit post-repair: 53,385 clips, 0 legacy, 0 extreme
  pages; residual flags are diagnostics/source-faithful.
- Python tests now **427 + 57 subtests** (+9 behavioral).
- GDScript: v2111c 29/0, v2111b 28/0, bake_regression 24/0,
  asset_manager 19/0, effect_overlay 12/0 — all under verified
  invocations (fixture isolation documented).
- Rendered QA: **110 subjects, 96 verified + 14 partial
  (visioncard multi-page), 0 incorrect, 25/25 checks**.
