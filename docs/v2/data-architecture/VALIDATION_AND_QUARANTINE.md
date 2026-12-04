# Validation & Quarantine

## Tooling (`tools/data_architecture/`)

| Command | Purpose |
|---|---|
| `cli.py schema [entity]` | list/show entity schemas (97 entities) |
| `cli.py validate FILE` | validate `{entity, record}` JSON; reports unknown fields preserved |
| `cli.py identity TEXT` | parse/validate canonical identity |
| `cli.py mappings` | validate all 5 mapping contracts |
| `cli.py check-references FILE` | find unresolved `*_ref` fields |
| `cli.py pack FILE` | validate content pack manifest (rights fail-closed) |

Library modules: `identity.py`, `schemas.py`, `mappings.py`,
`packs.py` — importable for V2.07 pipeline.

## Checks implemented

- Schema: required fields, types, enums, `$unresolved` legality,
  unknown-field reporting.
- Identity: grammar, regions, form charset, collision keys.
- Mappings: contract structure, confidence/class vocab, per-field
  provenance fields.
- Packs: required fields, pack_id/region, CUSTOM `custom_*` refs,
  rights vocabulary + fail-closed runtime_usage.
- References: `*_ref` fields resolved against known ids in file.

## Quarantine policy

Records failing validation or hitting conflict rules go to
quarantine with reason + candidates; never silently fixed.
Quarantine is inspectable (`check-references` + validate reports);
resolution requires evidence or owner decision.

## Determinism

All validators pure functions of input; error lists sorted/stable
→ identical inputs produce identical reports (test-friendly).

## V2.07 additions (planned)

`resolve.py` (conflict rules 1–11), `normalize.py` (staging→
canonical), gacha rate-table validator (totals/eligibility/
guarantee consistency), event-state separation checks.
