# V2.04 — Character Progression

Registry: MEC-PROG-01/02/03. Verification: PARTIAL.

## Data foundation (VERIFIED presence)

- `F_UNIT_MST` (4,127 GL / 3,988 JP), `F_UNIT_GROW_MST` (per-level
  stat growth), `F_ABILITY_MST`/`F_ABILITY_PANEL_MST` (1,216 panels —
  ability grid), `F_ABILITY_EGG_MST`/`F_ABILITY_EGG_RANK_MST`.
- Awakening: `F_AWAKENING_MATERIAL_MST`/`_ITEM_MST`,
  `F_UNIT_AWAKEN_MST`, `F_NEO_VISION_*` (1,218/1,150/58/179/377),
  `F_EX_EQUIP_MST` (149).
- `F_TMR_*` family (~70 tables incl. `F_TMR_ABILITY_MST` 4,309,
  `F_TMR_SET_MST` 368, `F_TMR_ITEM_MST` 701), `F_STMR_*`.
- `F_UNIT_FRAGMENT_*` (merge), `F_UNIT_CONVERT_*`,
  `F_SAME_*`/`F_SAME_ABILITY_MST` (duplicate handling), `F_DUMMY_*`.
- `F_LATENT_ABILITY_*` (~30 tables), `F_EQUIP_*` (~20),
  `F_MATERIA_*` (~25), `F_VISION_CARD_*` (~40), `F_ESPERS_MST` (577),
  `F_ESPERS_LEVEL_MST` (11,547), `F_ESPERS_SKILL_MST` (20,113).
- Exvius: `exvius_progression.py`, `restore_awakening_data.py`,
  `derive_unit_stats.py` (derived-never-stored, V2.03 confirmed).

## Rules (PARTIAL)

- **Rarity/forms:** unit has rarity + Neo Vision/EX forms via separate
  awakening paths; form switching gated by unlock state.
- **XP/leveling:** `F_UNIT_GROW_MST` per-level deltas; XP curve
  era-dependent; level cap + cap-break items exist.
- **Awakening:** consumes awakening materials (`F_AWAKENING_MATERIAL_*`);
  standard vs Neo Vision vs EX = distinct paths.
- **Duplicates:** same-unit copies convert to shards/items
  (`F_UNIT_FRAGMENT_*`, `F_UNIT_CONVERT_*`); fusion rules PARTIAL.
- **Trust/TMR:** trust% grows by battle use; at thresholds unlocks
  TMR (`F_TMR_*`) / STMR (`F_STMR_*`) abilities.
- **Ability enhancement:** `F_ABILITY_EGG_*` + enhancement items;
  panel grid positions per unit.
- **Latent abilities:** `F_LATENT_ABILITY_*` — grid sockets,
  unlock via items/levels.
- **Equipment restrictions:** per-unit equip-type whitelist;
  materia slots separate (`F_MATERIA_*`); vision cards
  (`F_VISION_CARD_*`) = portrait/card system with own progression.
- **Espers:** `F_ESPERS_MST`+`F_ESPERS_LEVEL_MST`+`F_ESPERS_SKILL_MST`;
  board-based SP allocation (community-documented), summon via
  gacha/lapis.
- **Unit enhancement materials:** `F_UNIT_MATERIAL_*`,
  `F_MEMORY_CRYSTAL_*` (memory crystals), pots.

## Explicit UNVERIFIED

- XP curve constants per era/level-cap.
- Awakening material counts per step.
- Trust% gain rates & TMR thresholds.
- Duplicate→shard conversion rates.
- Esper board layout rules.
- All obfuscated numeric fields.
