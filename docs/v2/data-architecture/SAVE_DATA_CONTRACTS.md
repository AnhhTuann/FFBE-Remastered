# Save Data Contracts (V2.06 — contracts only, no engine)

Versioned JSON per save slot; immutable definitions separate from
mutable player state (see DATA_ARCHITECTURE.md).

## Files per slot

```
save_slots/<slot>/
  profile.json        player profile + settings
  state.json          mutable player state (SCHEMA_VERSION)
  ledger.jsonl        append-only transaction log
  pins.json           content pack versions
```

## state.json top-level (contract)

```
schema_version
player {id, name, created, timezone, playtime}
units_owned[]        unit instances {def_ref, level, exp, awakening,
                     neo_vision, brave_shift, trust, equip[], latent[]}
items{}              item_id -> count
currencies{}         currency_id -> balance
parties[]            {name, slots[5+friend], formation}
equipment_instances[] {def_ref, enhance_level, materia[]}
story_progress{}     node_id -> completed
world_state{}        town assignments, unlocks
event_progress{}     event_occurrence_id -> {state, stage_progress,
                     claimed_rewards[], exchange_stock_used}
gacha_history[]      {banner_ref, pulls, results[], seed, ts}
pity_state{}         pity_policy_id -> {counter, last_reset}
endgame_progress{}   mode_ref -> {best_score, clears, claims}
vision_cards{}       card_id -> {level, exp, unlocked}
espers{}             esper_id -> {level, sp_alloc{}, board}
custom_progress{}    custom_* namespace state
settings             (may live in profile.json)
```

## Integrity contracts

- Every state mutation goes through a **transaction**:
  `{txn_id, type, payload, idempotency_key, ts}` appended to
  ledger BEFORE applying; replay rebuilds state (crash-safe).
- Idempotency keys: `summon:{seed}`, `claim:{event}:{reward}:{occ}`,
  `purchase:{offer}:{txn}` — duplicates rejected.
- Atomic file write: tmp → fsync → rename; per-file sha256.
- Migrations: `schema_version` int; forward-only migration
  functions; fixtures per version (synthetic only).
- Recovery: checksum fail → restore newest valid backup slot;
  ledger replay for derived consistency.
- Clock: local time + recorded UTC offset; daily/weekly buckets
  by player timezone; rollback → warn only.

## Definition pins

`pins.json` records pack_id+version per domain so content updates
migrate deterministically; unknown pins → quarantine state, not
crash.
