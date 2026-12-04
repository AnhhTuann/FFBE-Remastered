# Identity & Region Model

## Format (authoritative)

`kind:REGION:native_id@form` — same grammar as V1
`game/core/content_id.gd`, extended to Python tooling
(`tools/data_architecture/identity.py`).

- `kind`: one of 90+ entity kinds (see identity.KINDS; mirrors
  schema entity names).
- `REGION`: `GL | JP | SHARED | CUSTOM | UNKNOWN`.
  - SHARED = evidence shows identical identity across regions
    (e.g., deduplicated `summons_stat_patterns`).
  - UNKNOWN = provenance unresolved — quarantine candidate.
- `native_id`: source-native identifier preserved verbatim
  (digits, tokens, `F_*_MST` names allowed via charset).
- `@form`: form/variant suffix, default `base`
  (neo_vision, brave_shift, ex, rarity variants, custom).

## Rules

1. Never merge records solely on equal native_id — GL/JP pairs
   with same id are DISTINCT identities (11 known collision
   pairs preserved).
2. CUSTOM identities (`*:CUSTOM:*` and `custom_*` refs) cannot
   overwrite originals — enforced by pack validator + ID prefix.
3. `collision_key = (kind, native_id)` groups potential
   cross-region pairs for audit without merging.
4. 21 unresolved_asset_only identities tracked as
   `status: unresolved` on assetreference records.
5. Aliases: `native_ids` map on records preserves per-region
   source ids; `unit.native_ids.{GL,JP}` pattern.

## Relationships

unit → unitform(s) → unitstats; unit.rarity + form_kind +
version define effective identity. Base-unit = form `base`;
variants carry their own `@form`.

## Implementation

- `identity.parse/serialize/validate_identities/collision_key`
- CLI: `python3 tools/data_architecture/cli.py identity "unit:JP:2001@neo"`
- Tests: roundtrip, all regions, collisions, malformed rejection.
