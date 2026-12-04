# V2.04 — Historical Event Mechanics

Registry: MEC-EVENT-01/02/03. Verification: PARTIAL structure;
original schedules/dates mostly UNVERIFIED.

## EV01–EV10 preservation

- Owner Event Center requirements (historical browsing, manual
  unlock, replay, regional identity, collabs, custom content) remain
  the target design — original online scheduling and Exvius Vortex
  are references, not replacements.

## Data foundation (VERIFIED presence)

- Story events: `F_EVENT_MST`/`_DETAIL_MST`/`_STAGE_MST`/
  `_STAGE_DETAIL_MST`/`_PARTY_MST`, `F_TEXT_EVENT_*`.
- Raid: `F_RAID_EVENT_MST`/`_DETAIL_MST`/`_ITEM_MST`/`_UNIT_MST`/
  `_ENEMY_MST`/`_LV_MST`/`_STAGE_MST`, `F_RAIDBATTLE_*` (~30 tables),
  `F_RAID_SUMMON_MST`/`_DETAIL_MST`/`_STEP_MST`,
  `F_GAUGE_EVENT_MST`/`F_GAUGE_MST` (break gauges),
  `F_RAID_SHOP_MST`/`_DETAIL_MST`/`_ITEM_MST`/`_LOTTERY_MST`.
- Farming/King Mog/challenge/exploration/seasonal: `F_FARMING_EVENT_*`
  (13 tables), `F_CHALLENGE_*` (~15 incl. `F_CHALLENGE_MST`
  128,622 records), `F_EXPLORATION_*` (~25), `F_SEASON_EVENT_*`
  (~30 incl. `F_SEASON_EVENT_ABILITY_MST` morale).
- Login/anniversary: `F_LOGIN_*`/`F_LOGIN_REWARD_MST`,
  `F_ANNIVERSARY_*` (~10), `F_PERIOD_*`/`F_PERIOD_LIMIT_*`.
- Missions/rewards: `F_MISSION_*` family, `F_EVENT_SHOP_*`,
  `F_EVENT_MISSION_*` (3,299).
- V2.03: Exvius `exvius_events.json` policy + Vortex seasons =
  REMASTERED_ADAPTATION; `restore_omitted_global_events` = community
  reconstruction (DATA_SUPPORTED, not original-complete).

## Event lifecycle (PARTIAL)

- Original: time-limited availability via server schedule; reruns
  announced; login campaigns tied to period tables.
- Exvius: all events permanently available via policy file + season
  filter — REMASTERED_ADAPTATION.
- Remastered target: Event Center with manual unlock/replay —
  CUSTOM_EXTENSION per owner EV01–EV10.

## Collaboration register

- Collab events exist across `F_EVENT_*`/`F_SEASON_EVENT_*`/
  `F_RAID_EVENT_*`; specific series (FF, FMA, etc.) evidenced in
  banner/text tables. **Completeness NOT claimed** — no defined
  source universe enumerated; per-series dates UNVERIFIED.
- Exvius Vortex "collab" season filter groups them — adaptation,
  not original taxonomy.

## Explicit UNVERIFIED

- Original event start/end dates, rerun schedules, reward values.
- First-clear vs repeat reward differentiation rules.
- Event currency drop rates & exchange shop stock.
- Bonus-unit drop mechanics.
