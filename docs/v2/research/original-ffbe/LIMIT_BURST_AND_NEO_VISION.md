# V2.04 — Limit Burst, Brave Shift & Modern Mechanics

Registry: MEC-LB-01. Verification: PARTIAL.

## Data foundation (VERIFIED presence)

- `F_LIMITBURST_MST` — 3,029 LB definitions.
- `F_LIMITBURST_LV_MST` — 306,503 rows (per-unit per-level).
- `F_LIMITBURST_SCLUSTER_MST` (96), `F_LIMITBURST_RANK_MST` (68),
  `F_LIMITBURST_BUFF_MST` (1,392), `F_LIMITBURST_SUBEFFECT_MST`
  (2,211), `F_LIMITBURST_ITEM_MST` (1,161), `F_LIMITBURST_STONE_MST`
  (60).
- `F_BRAVE_SHIFT_MST` (250), `F_BRAVE_SHIFT_CONDITION_MST` (320),
  `F_BRAVE_SHIFT_EFFECT_MST` (158).
- `F_TRANCE_*` family (~50 tables incl. `_RANK_MST` 578 rows),
  `F_NEO_VISION_UNIT_LIST_MST` (1,218), `F_NEO_VISION_MISSION_MST`
  (1,150), `F_EX_EQUIP_*` (149/180/181/185/217), `F_VISION_CARD_*`
  family.

## Rules (PARTIAL, community-documented)

- **LB gauge:** fills via damage dealt/taken; fill rate per point and
  max gauge era-dependent; LB level 1-30; crystal items
  (`F_LIMITBURST_STONE_MST`, `F_LIMITBURST_ITEM_MST`) grant levels.
- **LB damage:** MAG-based formula, distinct from normal attacks —
  multiplier per LB level in `F_LIMITBURST_LV_MST` (obfuscated
  values, UNVERIFIED).
- **Super LB (SLB):** Neo Vision units' enhanced LB; `F_NEO_VISION_*`
  tables confirm existence; trigger conditions PARTIAL.
- **Brave Shift:** toggle active ability consuming shift gauge;
  duration/cooldown/conditions in `F_BRAVE_SHIFT_CONDITION_MST`;
  role-shift (new stats/effects) vs trance forms — distinct mechanics.
- **Neo Vision:** unit form via awakening path; `F_NEO_VISION_UNIT_LIST_MST`
  links units; vision cards (`F_VISION_CARD_*`) = separate system.
- **Trance:** long-duration transformation (`F_TRANCE_*`); JP/GL era
  differences documented in GL_JP doc.
- **Leader Skills:** `F_LEADER_SKILL_MST` (1,216) — aura/passive
  scope by unit category; stacking with equip/passives PARTIAL.
- **Morale:** battle/event-specific resource — `F_SEASON_EVENT_ABILITY_MST`
  + morale field effects; formula UNVERIFIED.
- **EX awakening:** `F_EX_EQUIP_MST` = equipment-slot extension;
  semantics PARTIAL.

## Explicit UNVERIFIED

- LB gauge fill rates, max levels per era, SLB trigger.
- Shift gauge fill/cooldown constants.
- Trance duration & stat-override rules.
- Morale gain/spend rates.
- All per-level numeric values in obfuscated fields.
