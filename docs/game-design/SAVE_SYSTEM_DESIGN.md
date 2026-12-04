# Save System Design

## Structure (PROPOSED)

- Multiple slots (e.g., 5) + auto-slot; per-slot directory:
  `profile.json` (player state), `definitions_version`, `ledger/`
  (append-only transaction log), `settings.json`.
- **Immutable definitions** (game data versioned by content pack)
  separated from **mutable player state** — enables content updates
  without save migration where schema stable.

## Player state covers

story progress · unit ownership/progression · inventory ·
currencies · party configs · event states · summon history ·
pity/guarantee counters · reward claim ledger · settings ·
content versions · RNG seeds (per battle/summon batch).

## Integrity

- Atomic writes: write-temp → fsync → rename; per-file checksums.
- Backup: rotating 3-slot backup per save; manual export/import.
- Corruption: checksum mismatch → restore last good backup;
  ledger replay reconstructs derived state.
- Migration: SCHEMA_VERSION field; forward-only migrations,
  tested fixtures per version (synthetic data only).
- Local date/time: device local time + optional UTC offset
  record; daily/weekly buckets keyed to player-selected timezone;
  clock rollback detected (warn, don't punish).
- Transaction boundaries: summon batch, reward claim, purchase —
  each atomic: validate → mutate → ledger → save checkpoint.

## Relation to evidence

Exvius SCHEMA_VERSION=2 per-slot JSON (V2.03) used as reference
pattern only — REMASTERED_ADAPTATION; original FFBE save format
server-side, UNAVAILABLE.
