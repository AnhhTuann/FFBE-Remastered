# V2.04 — Table Name & Count Reconciliation (V2.05 correction)

Authoritative source: `content-local/inventory/inventory.db`
(`inventory_cli.py table|search`). Counts below are **cross-provider
totals** in `table_stats` (Elvlin ndjson universe, 367 unique tables)
plus aEnigmatic/DanUgore `datasets` (32+30 curated JSON datasets).
Counts cited inside earlier V2.04 subsystem docs were per-source-
instance estimates and are superseded by this table.

## Confirmed present — core battle/progression tables

| table | records |
|---|---:|
| F_LIMITBURST_LV_MST | 306,503 |
| F_CHALLENGE_MST | 128,622 |
| F_ABILITY_MST | 185,084 |
| F_AI_MST | 99,936 |
| F_EFFECT_GROUP_MST | 58,099 |
| F_EFFECT_MST | 35,341 |
| F_CHAIN_FAMILY_DETAIL_MST | 13,787 |
| F_LIMITBURST_MST | 14,837 |
| F_MISSION_MST | 53,203 |
| F_STORE_ITEM_MST | 40,591 |
| F_DUNGEON_MST | 9,752 |
| F_MONSTER_SKILL_SET_MST | 10,396 |
| F_UNIT_MST | 29,128 |
| F_EQUIP_ITEM_MST | 25,860 |
| F_ITEM_MST | 19,306 |
| F_MATERIA_MST | 5,091 |
| F_RECIPE_MST | 4,466 |
| F_AREA_MST | 3,896 |
| F_MONSTER_DICTIONARY_MST | 3,320 |
| F_VISION_CARD_MST | 1,034 |
| F_MAP_ROUTE_MST | 1,006 |
| F_LEADER_SKILL_MST | 797 |
| F_UNIT_GROW_MST | 846 |
| F_GACHA_STORE_MST | 1,420 |
| F_GACHA_DETAIL_EXTRA_MST | 606 |
| F_HIDDEN_SKILL_MST | 273 |
| F_LIMITED_SKILL_MST | 319 |
| F_QUEST_MST | 269 |
| F_GACHA_SELECT_UNIT_MST | 234 |
| F_PROCESS_TYPE_MST | 203 |
| F_RB_SS_MST | 424 |
| F_STORY_MST | 41 |
| F_TOWN_MST | 80 |
| F_WORLD_MST | 7 |
| F_CHAIN_FAMILY_MST | 30 |
| F_SP_CHALLENGE_MST | 1,468 |
| F_TROPHY_MST | 102 |
| F_GLORY_MISSION_MST | 6 |
| F_EXCHANGE_SHOP_ITEM_MST | 47 |
| F_IMPORTANT_ITEM_MST | 606 |
| F_AWARD_MST | 34 |
| F_LOGIN_BONUS_MST | 1 |
| F_BEAST_MST | 20 |

## aEnigmatic/DanUgore curated datasets (32 GL / 30 JP)

`units, skills_ability, items, equipment, limitbursts, monster_ai,
monster_skills, monster_skillsets, missions, towns, dungeons, worlds,
vision_cards(+exp/stat patterns), materia, unit_latent_skills,
unit_brave_shift, field_effects, currency_exchange, unit_selection`
— semantic field names readable (non-obfuscated).

## Cited in V2.04 docs but NOT present in acquired sources

These names came from Exvius server Python modules / community
references, **not** shipped client tables. Treat as UNVERIFIED
server-side references; subsystem claims remain PARTIAL/UNVERIFIED:

- Battle/encounter: `F_MISSION_PHASE_MST`, `F_BATTLE_LOTTERY_*`,
  `F_MONSTER_PARTS_MST`, `F_MONSTER_MST`, `F_MONSTER_SKILL_MST`,
  `F_AI_PARAM_MST*`, `F_RANDOM_SKILL_MST`, `F_MISSION_DROP_MST`,
  `F_MISSION_MONSTER_MST`, `F_GAUGE_*`.
- Progression: `F_TMR_*`, `F_STMR_*`, `F_UNIT_FRAGMENT_*`,
  `F_UNIT_CONVERT_*`, `F_AWAKENING_*`, `F_LATENT_ABILITY_*` (MST
  form; dataset `unit_latent_skills` exists), `F_ESPERS_*`,
  `F_EX_EQUIP_*`, `F_NEO_VISION_*`, `F_BRAVE_SHIFT_*`, `F_TRANCE_*`,
  `F_VISION_CARD_*` (partial MSTs exist).
- Economy: `F_CURRENCY_*`, `F_LAPIS_*`, `F_ENERGY_*`,
  `F_FRIEND_POINT_*`, `F_GIL_*`, `F_MONEY_*`, `F_OBJECTIVE_*`,
  `F_CRAFT_*`, `F_EXCHANGE_SHOP_MST`, `F_EXCHANGE_LIMIT_MST`,
  `F_EVENT_SHOP_*`, `F_LIMITED_SHOP_*`, `F_SHOP_MST` variants.
- Events/endgame: `F_EVENT_MST` family, `F_RAID_*`, `F_RAIDBATTLE_*`,
  `F_FARMING_*`, `F_EXPLORATION_*`, `F_ANNIVERSARY_*`, `F_PERIOD_*`,
  `F_ARENA_*`, `F_COLOSSEUM_*`, `F_EXPEDITION_*`, `F_TOWER_*`,
  `F_RUINED_*`, `F_SURVIVAL_*`, `F_PARADE_*`, `F_TRIAL_*`,
  `F_DARK_VISION_*`, `F_COW_*`, `F_CLASH_OF_WILLS_*`.
- World/story partial: `F_SCENARIO_*`, `F_EPISODE_*`,
  `F_WORLD_MAP_*`, `F_ROUTE_*` (real: `F_MAP_ROUTE_MST`),
  `F_EXPLORATION_*`, `F_DUNGEON_EVENT_*`.

## Rule going forward

- "Unavailable in acquired sources" ≠ "permanently unavailable":
  server-transmitted tables may exist but were never shipped;
  only re-acquisition or official disclosure could change this.
- GDD/V2.06+ must source runtime tables ONLY from confirmed-present
  names above or new verified acquisitions.
