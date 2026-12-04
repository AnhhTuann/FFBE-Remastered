# Source Mapping Specification

Contracts: `data/canonical/mappings/<provider>.json` — validated
by `tools/data_architecture/mappings.py` + `cli.py mappings`.

## Providers (5 contracts, actual inventory-verified presence)

| Provider | Rev | Region | Datasets declared | Field mappings |
|---|---|---|---|---|
| aenigmatic-gl | 9572737 | GL | 21 | 45 |
| aenigmatic-jp | ea7d9fa | JP | 21 | 45 |
| danugore | ce7d98a | GL+JP | 2 | 2 |
| elvlin | 39 | GL | 8 tables | 8 |
| daddyraegen | f82d603 | GL+JP | 3 | 3 |

## Per-field record

`{native, canonical, transform, confidence, class, limitations}`

- `class`: original_shipped | community_interpretation |
  offline_modification | authored_extension.
- `confidence`: VERIFIED | PARTIAL | UNVERIFIED.
- Elvlin mappings deliberately UNVERIFIED + token-preserving —
  obfuscated fields never guessed.
- aEnigmatic fields readable → PARTIAL pending semantic review.

## Priority order (per milestone)

1. aEnigmatic readable fields (units, skills, items, equipment,
   limitbursts, monster_*, missions, towns, dungeons, worlds,
   vision_cards, materia, latent, brave_shift, field_effects,
   currency_exchange, unit_selection).
2. DanUgore supplementary tables.
3. Elvlin token-preserving staging only.
4. DaddyRaegen = asset metadata only (no gameplay fields).

## Incremental registry

V2.07 extends contracts per-domain; contract files are the single
source of field-level provenance. Unknown tokens stay in staging
with `native` preserved — no semantic assignment without evidence.
