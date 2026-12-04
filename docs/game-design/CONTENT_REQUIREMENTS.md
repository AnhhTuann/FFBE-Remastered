# Content & Data Requirements (V2.06–V2.08 input)

## Identity model

- Region-aware IDs: `gl_*`, `jp_*`, `custom_*` prefixes; GL/JP ID
  collisions preserved as distinct entities (V2.02 rule).
- Source provenance per record: provider, revision, region,
  original-vs-reconstructed flag, rights status.
- Original vs reconstructed: aEnigmatic/DanUgore = structured
  original-derived; Elvlin overlays = client tables (authored
  reconstructions possible — flag per pack); community rates =
  never original.

## Custom namespace (EV10)

`custom_*` ID space for units/banners/events/bosses/stages/items;
validated import packs (schema check + rights metadata + conflict
scan); cannot shadow GL/JP IDs — enforced by validator.

## Content packs & versioning

- Pack = manifest {id, version, region, contents[], checksums,
  rights, provenance}; packs compose into runtime dataset.
- Version pinning per save; migration path documented.

## Validation requirements

- Referential integrity: every unit→skill/equip/leader/LB ref
  resolves or is flagged MISSING (never silent).
- Region separation: no cross-region merge by ID alone.
- Rights metadata required on every pack; redistribution stays
  BLOCKED until gate.
- Unsupported effect codes: carried through with
  STATUS_UNKNOWN semantics — not dropped.

## Missing data handling

Explicit MISSING markers at three levels: record absent /
field undecoded / asset unresolved — each with reason code and
provenance hint. V2.02 research inventory ≠ runtime database;
V2.06 defines canonical schema from confirmed tables only
(TABLE_RECONCILIATION.md).

## Asset references

Runtime asset refs keyed by content-pack asset IDs; unresolved
CPK/ACB/USM/CGG items listed in diagnostics (V2.08).
