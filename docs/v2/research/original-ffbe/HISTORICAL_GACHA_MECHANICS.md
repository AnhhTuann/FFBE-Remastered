# V2.04 — Historical Gacha Mechanics

Registry: MEC-GACHA-01/02/03. Verification: **UNVERIFIED** for all
rates/pools (server-transmitted, never shipped); structure PARTIAL.

## SM01–SM04 preservation (exact owner requirements)

- **SM01:** Standard, ticket, EX, friend point and other summon pools —
  per-pool versioned group identity, eligible units and recorded rates.
- **SM02:** Limited, step-up, guaranteed/pity and historical banner
  rules — clear rates/steps/guarantees; unverified rates flagged.
- **SM03:** Lapis, gil, tickets, energy and mode-specific resources —
  no negative balances; offline spend/earn calls recorded.
- **SM04:** Duplicate handling, unit exchange, coin/token shops —
  correct transactions and idempotent exchanges.

## Source truth (from V2.03)

- `ffbe_gacha.py`: *"the rates are ours. They were transmitted, never
  shipped"* → **all rates/pools = authored/community**, NOT retail.
- Catalogue 273 banners (mixed provenance), community 369 (fandom),
  standard identity shipped / pool authored; JP pools incomplete
  (`source_complete_original_pools=false`).
- Retail rates: **UNAVAILABLE** (server-transmitted, never in client).

## Data foundation (VERIFIED presence)

- `F_GACHA_STORE_MST` (725), `F_GACHA_MST` (395),
  `F_GACHA_DETAIL_EXTRA_MST` (147,120), `F_GACHA_SELECT_UNIT_MST`
  (24,014), `F_GACHA_UNIT_LIST_MST`, `F_GACHA_UNIT_LIST_MST_DETAILED`,
  `F_GACHA_ITEM_MST`/`_UNIT_MST`/`_LIMITED_MST`/`_STEP_MST`/
  `_TICKET_MST`, `F_GACHA_GROUP_MST`/`_UNIT_MST`/`_ITEM_MST`/
  `_BANNER_MST`/`_DETAIL_MST`, `F_GACHA_BANNER_*` (~15 tables),
  `F_GACHA_STEP_MST` (188), `F_GACHA_TICKET_MST` (317),
  `F_GACHA_RESET_MST` (61), `F_GACHA_MISSION_MST` (1,245),
  `F_GACHA_BONUS_MST`/`_PICKUP_MST`, `F_GACHA_LOTTERY_MST`,
  `F_GACHA_LOTTERY_ITEM_MST` (23,949 — DanUgore),
  `F_LIMITED_BANNER_*` (~12 tables), `F_GACHA_COLLECTION_*`.
- `F_TEXT_GACHA`/`F_TEXT_GACHA_BANNER`/`F_TEXT_GACHA_TAB` — localized
  banner names/descriptions.

## Banner types (PARTIAL — structure evidenced)

- Standard summon, Rare summon, Ticket summons, EX summons,
  Friend Point summons, Limited/featured banners, collab banners,
  step-up summons, guaranteed/selector summons (`F_GACHA_SELECT_UNIT_MST`).
- Banner grouping by era/season: `F_GACHA_BANNER_SEASON_*`,
  `F_GACHA_GROUP_*`; `F_LIMITED_BANNER_*` for limited pools.
- Step-up: `F_GACHA_STEP_MST` (188) + `F_GACHA_MST.step` fields —
  structure exists; guarantee thresholds UNVERIFIED.
- Pity: no dedicated pity table found; any pity = banner-config or
  server-side → UNAVAILABLE for retail values.
- Duplicate handling: unit shards/convert per CHARACTER_PROGRESSION.
- Summon coins/tokens: `F_GACHA_TICKET_MST`, `F_GACHA_ITEM_*`.
- Exchange shops: separate `F_EXCHANGE_SHOP_*` tables.
- Summon history: `F_GACHA_HISTORY`-class tables — presence PARTIAL.

## What is NOT claimed

- No retail drop rates, pool weights, guarantee %, or pity thresholds.
- Elvlin/authored rates must be labeled REMASTERED_ADAPTATION or
  CUSTOM_EXTENSION — never ORIGINAL_RULE.
- Historical banner dates/features only where independently
  documented (community wikis); absent → UNVERIFIED.

## For V2.05

- Any proposed offline rates = explicit REMASTERED_ADAPTATION,
  requiring owner approval; design targets SM01–SM04.
