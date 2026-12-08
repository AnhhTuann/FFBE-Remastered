# V2.11.2 — Full-Catalog Animation Fidelity Audit

Tool: `tools/assets/fidelity_audit.py` (new, V2.11.2B).
Output (local, restricted-adjacent): `content-local/reports/v2.11.2/fidelity_clips.jsonl` (per-clip, ~37 MB) + `fidelity_summary.json`.

## Coverage

- Clips inspected: **53,332** (all valid baked slots at audit time).
- Formats: `ffbe-strip-2` 52,446 · `ffbe-strip-1` (legacy) 886.
- Status: 53,332 `ok`, 0 unreadable.
- Memory-bounded streaming over existing cache PNGs/JSON — no rebake.

## Diagnostic flags (counts = clips carrying the flag)

| Flag | Clips | Interpretation |
|------|-------|----------------|
| suspect_duplicate_frames | 1,025 | consecutive identical cells — common in holds; needs spot-check |
| legacy_format_strip1 | 886 | pre-V2.11 bake format → rebake scheduled (F-004) |
| has_invisible_frames | 379 | ≥1 fully-transparent frame — includes intentional fades/holds |
| visible_invisible_visible | 258 | mid-anim invisible run — reviewed: mostly effect windows (cf. F-001) |
| long_single_frame_hold | 122 | single frame held >60 ticks |
| trailing_invisible | 88 | invisible tail (e.g. death/end poses) |
| leading_invisible | 56 | invisible head |
| extreme_page_size | 48 | strip page >4096 px in a dimension (strip-1 legacy mostly) |
| long_trailing_invisible | 28 | long invisible tail |
| degenerate_cell | 25 | tiny (<8px) frame cells |
| suspect_bbox_jump | 21 | pivot-space bbox jump (metric fixed mid-audit: pivot = bottom-center of canvas, cgg.py:358-361) |
| long_mid_invisible_run | 16 | incl. CKR F-001 |
| fully_invisible_animation | 9 | see below |

By kind: unitform carries nearly all flags; enemies only 69 (mostly
duplicate-frame holds); visioncards 181.

## Fully-invisible animations (9)

1-frame clips with zero opaque pixels — source-degenerate rows:

- `limit_move`: unitform:100004703/704/705/706, 209000903/209000904
- `win`: unitform:401004905/906/407 (401004907)

Classification pending per-clip source inspection; likely
"missing/invalid source data" rather than bake defects (single CGS row
referencing an empty/opacity-0 CGG frame).

## Limit Burst presentation signals

- `limit_atk`: 231 clips with invisible frames, 199 visible→invisible→
  visible — the dominant pattern is the character hiding while a
  **separate `limit_atkeff` effect clip** plays (viewer does not
  composite effect tracks). This is a presentation-layer gap, not a
  sprite-reconstruction defect (F-001 generalizes).
- `limit_atkeff` clips exist for many units (e.g. CKR 23703×753 page) —
  they are baked and viewable as separate animations.

## Method notes / limitations

- Flags are diagnostics, not verdicts; per-clip evidence is in the
  JSONL (frame rects, delays, alpha coverage, bbox trajectory).
- `suspect_bbox_jump` uses strip-2 pivot metadata; strip-1 clips are
  excluded (noted per record).
- GIF-fallback clips baked after this audit (53 slots) are
  `source_kind=provider_gif` and were not part of the 53,332.

## Post-repair re-audit (V2.11.2 phase F/G)

Re-run after 53 GIF-fallback bakes + 886 strip-1→strip-2 rebakes:
`content-local/reports/v2.11.2/fidelity_rerun/` — **53,385 clips**.

- formats: ffbe-strip-2 **100%** (was 52,446 + 886 strip-1)
- `legacy_format_strip1`: **0** (was 886)
- `extreme_page_size`: **0** (was 48)
- `degenerate_cell`: 9 (was 25)
- `suspect_duplicate_frames`: 1,024 (was 1,025)
- invisible-frame family unchanged (379/258/122/88/56/28/16/9) —
  source-faithful intentional behavior, not bake defects
- `suspect_bbox_jump`: 21 — clustered families (Tide Rider Skaha ×6,
  Wild Rose Firion ×4, Assassin Shadow ×4, Billy ×4, Ang ×2, Vlad ×1);
  consistent with intentional dash/teleport Limit Burst motion —
  classified "suspected anomaly, likely intentional, unverified"
