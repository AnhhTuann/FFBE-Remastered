# V2.04 — GL vs JP Mechanics Differences

Registry: MEC-GLJP-01. Verification: PARTIAL.

## Regional data foundation (VERIFIED presence)

- aEnigmatic GL: 32 entries, 121,093 records; JP: 30 entries
  (+1 dedup `summons_stat_patterns`), 116,453 records.
- Elvlin rev39: 591 ndjson / 367 unique tables — GL client data;
  JP overlay variants exist as multi-instance tables (108 tables
  with multiple physical files).
- `region_diff` computed for 30 GL/JP table pairs (V2.02).
- V2.03: JP uses client-side battle-oracle chain; GL resolves
  server-side — confirmed architectural difference.

## Documented differences (PARTIAL)

- **Content availability:** JP has exclusive units/events
  (e.g., earlier NE VI releases, JP-only collabs); GL has its own
  exclusives. Do NOT merge by matching IDs.
- **Battle resolution:** JP client oracle chain
  (`F_MISSION_PHASE_MST→LOTTERY→GROUP→MONSTER_PARTS→SKILL`);
  GL server-side → mechanics identical in principle but data path
  differs.
- **Gacha pools:** JP pools incomplete in community data
  (`source_complete_original_pools=false`); GL catalogue larger.
- **Text/localization:** separate text tables; same IDs may map to
  different strings.
- **Stat patterns:** `summons_stat_patterns` deduplicated between
  regions — identical file, region-shared.
- **Trance/Brave Shift/NE VI era timing:** JP typically earlier;
  capability tables may differ per region snapshot.
- **Events:** regional exclusives + different rerun schedules.

## Rules for registry

- Every mechanic record carries `region_era`; GL-only, JP-only,
  and shared rules stored separately.
- ID collision ≠ same mechanic — regional definitions preserved
  (per V2.02 collision preservation).
- Elvlin rev39 = GL snapshot; JP mechanics inferred from aEnigmatic
  JP + DanUgore JP entries only.

## Explicit UNVERIFIED

- Per-era stat/formula differences within each region.
- Whether any formula constant differs GL vs JP (no evidence found
  of numeric divergence; community treats formulas as shared).
- JP-exclusive mechanic tables not yet diffed row-level.
