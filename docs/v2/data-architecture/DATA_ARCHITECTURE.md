# V2.06 — Data Architecture

## Layers (lifecycle)

```
immutable raw sources (content-local, verified V2.01/V2.02)
→ source adapters (mappings/*.json contracts)
→ staging records (token-preserving, obfuscated fields intact)
→ identity resolution (identity.py, kind:REGION:native_id@form)
→ canonical normalization (V2.07; NOT in V2.06)
→ validation & quarantine (schemas.py + cli.py)
→ authorized content packs (packs/*.json, rights fail-closed)
→ Godot repositories/loaders (V2.09+)
→ player save state (contracts in SAVE_DATA_CONTRACTS.md)
```

## Storage decision

- **Canonical definitions:** JSON files under `data/canonical/`
  (schemas, mappings, packs, fixtures). Rationale: human-diffable,
  Godot loads JSON natively, volumes modest after selective
  extraction; SQLite reserved for derived indexes if V2.07 volume
  demands (revisit then).
- **Research inventory DB** (`content-local/inventory/inventory.db`)
  stays research-only — NOT the runtime DB.
- **Player state:** versioned JSON per save slot (SAVE_DATA_CONTRACTS).
- **Ledgers:** append-only JSONL inside save dir.
- **Assets:** content-addressed refs via AssetReference records;
  binaries stay in content-local until rights gate.

## Boundaries kept explicit

- V2.02 inventory = research index, not runtime.
- Raw sources immutable; staging preserves unknown tokens.
- Canonical ≠ normalized: schemas define shape; V2.07 fills data.
- Mutable player state never mixes with immutable definitions.
- Full scope retained (TMR/STMR/Esper/NV/BS/VC/endgame/collab)
  even where providers lack tables — mapped as REMASTERED/
  CUSTOM pending evidence, not dropped.

## GDD approval scope

Owner approved GDD direction + continuation. Provisional formulas,
balance, rates, pity, rights remain UNAPPROVED — all configurable.
