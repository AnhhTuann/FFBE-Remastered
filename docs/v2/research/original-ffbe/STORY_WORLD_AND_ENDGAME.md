# V2.04 — Story, World & Endgame

Registry: MEC-STORY-01, MEC-ENDGAME-01. Verification: PARTIAL.

## Data foundation (VERIFIED presence)

- Story: `F_SCENARIO_*` family (~40 tables), `F_STORY_*` (~15),
  `F_EPISODE_*`/`F_EPISODE_UNIT_*`/`F_EPISODE_BUFF_MST`,
  `F_SEASON_*`/`F_SEASON_PASS_*`, `F_QUEST_*` (~15),
  `F_WORLD_MAP_*`, `F_ROUTE_*`/`F_ROUTE_BATTLE_*`,
  `F_TOWN_*`/`F_TOWN_UNIT_*`/`F_TOWN_GROUP_*`/`F_TOWN_EVENT_*`,
  `F_EXPLORATION_*` (~25), `F_DUNGEON_*`/`F_DUNGEON_EVENT_*`,
  `F_EVENT_SCENARIO_*`/`F_EVENT_STAGE_*`.
- Endgame: `F_ARENA_*` (~25 incl. `F_ARENA_RANKING_MST` 10,473,
  `F_ARENA_REWARD_MST`), `F_COLOSSEUM_*` (~15),
  `F_EXPEDITION_*` (~15 incl. `F_EXPEDITION_TREASURE_MST` 11,996),
  `F_TOWER_*`/`F_TOWER_OF_*` (~25), `F_RUINED_*`/`F_RUIN_TOWER_*`,
  `F_SURVIVAL_*` (~12), `F_PARADE_*` (~15),
  `F_TRIAL_*`/`F_TRIAL_CHAMBER_*` (~20), `F_CHALLENGE_*`.
- V2.03: Exvius modules for Arena/Colosseum/Challenges/Expeditions/
  Shops/Fortuna/Field Treasures/Tower/RM/Survival/Parade — all
  reconstructed locally; Dark Visions UNVERIFIED (no dedicated module).

## Story/world (PARTIAL)

- Main story = seasons/chapters with world maps, routes, towns;
  dialogue via scenario tables + text tables; movies = separate
  packs (V2.03).
- Towns: unit-assignment buffs (`F_TOWN_*`); exploration = grid
  dungeon-crawl mode (`F_EXPLORATION_*`).
- Unlock conditions: quest/mission prerequisites; era-dependent.

## Endgame modes (PARTIAL)

- **Arena:** ranked PvP; original = server-validated; Exvius =
  local score formulas (REMASTERED_ADAPTATION per V2.03).
- **Colosseum:** boss-rush mode; local adaptation.
- **Expeditions:** idle/resource missions; `F_EXPEDITION_TREASURE_MST`.
- **Tower/Ruin Tower:** climbing challenges.
- **Survival/Parade:** wave/escort modes.
- **Trials/Chambers:** `F_TRIAL_*`/`F_TRIAL_CHAMBER_*` — challenge
  rooms.
- **Challenges:** `F_CHALLENGE_MST` 128,622 — large challenge table.
- **Dark Visions:** endgame boss-rush; original scoring rules vs
  Exvius local-score adaptation — **UNVERIFIED** dedicated module
  (V2.03); original tables `F_DARK_VISION_*` presence PARTIAL.
- **Clash of Wills:** `F_CLASH_OF_WILLS_*`/`F_COW_*` tables exist;
  original = server co-op; Exvius = local solo adaptation.

## Explicit UNVERIFIED

- Exact scoring formulas (Arena/CoW/DV).
- Unlock prerequisites per mode.
- Reward tables per mode.
- Dark Visions availability in Exvius rev39.
