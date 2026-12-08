# V2.11.2 — Data Integrity Report (partial, phases A–C)

## §9 Cache/scan count reconciliation — RESOLVED

Question: 53,339 cache-audit clips vs 53,332 scan valid slots (Δ=7).

Method: compared every `*.json` under `<viewer>/baked/` against the
manifest's `anims[*].json` paths (authoritative, post-rebuild).

Current state (post V2.11.2 repairs):

- Clip JSON files on disk: **53,390**
- Manifest `status=baked` entries (unique): **53,385**
- True orphans: **5** — all synthetic test fixtures baked into the SSD
  viewer dir by earlier fixture runs:
  - `fixture__knight/main/{idle,jump,limit,move}` (4)
  - `fixture__mage/main/attack` (1)

Reconciliation of the original Δ=7: 5 fixture clips + 2 clip files that
existed at audit time but were superseded/renamed during the V2.11.1d
requeue and V2.11.2 rebake batches (strip outputs replaced in place;
page-file naming changed between strip-1 and strip-2). No valid cache
was lost; no manifest entry points at a missing file (0 mismatches in
`cache_audit` re-run basis; manifest rebuild succeeded with 0 collisions).

Notes:
- `unitform:unit:GL:*` / `unitform:unit:JP:*` directory names are VALID
  manifest subjects (keys contain `:` separators encoded by `_safe_key`),
  not stale entries — verified against manifest paths.
- Fixture clips are project-owned synthetic assets; they do not affect
  catalog counts. Optionally purge `baked/fixture__*` from the SSD
  viewer dir (owner decision; harmless either way).

## Manifest totals (post-repair)

- subjects 10,692 · anim slots 127,207
- baked 53,385 (100% ffbe-strip-2) · no_timing_data 73,776 ·
  ready 31 · missing_cgg 15
- queue jobs.db: done 52,325 / failed 27 / pending 0 (unchanged)
