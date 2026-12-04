# V2.04 — Equipment, Items & Economy

Registry: MEC-ECON-01. Verification: PARTIAL (tables VERIFIED;
rates/prices mostly UNVERIFIED).

## Data foundation (VERIFIED presence)

- Equipment: `F_EQUIP_MST` + `F_EQUIP_ABILITIES_MST`,
  `F_EQUIP_ENHANCE_MST` (5,248), `F_EQUIP_SELL_MST` (5,514),
  `F_WEAPON_*`/`F_ARMOR_*`/`F_ACCESSORY_*` families,
  `F_TRUE_*` (True Doublehand/Dual Wield flags), `F_LIMITED_EQUIP_*`.
- Items: `F_ITEM_MST`, `F_ITEM_USE_MST` (13,930), `F_USE_ITEM_MST`
  (5,192), `F_ITEM_SHOP_MST` (3,444), `F_EXCHANGE_SHOP_MST` (1,413),
  `F_EXCHANGE_SHOP_ITEM_MST` (24,613), `F_EXCHANGE_SHOP_UNIT_MST`
  (9,321), `F_EXCHANGE_LIMIT_MST` (2,254).
- Crafting: `F_CRAFT_*` family (`F_CRAFT_MST` 54, `F_CRAFT_LIST_MST`
  4,754, `F_CRAFT_FUSION_MST` 138).
- Currency: `F_CURRENCY_MST`, `F_CURRENCY_LIMIT_MST`, `F_PAYMENT_*`,
  `F_LAPIS_*`, `F_MONEY_*`/`F_MONEY_SHOP_MST` (130),
  `F_FRIEND_POINT_*` (13,441 uses), `F_GIL_*`.
- Missions/objectives: `F_MISSION_OBJECTIVE_MST` (189,110),
  `F_OBJECTIVE_MST`/`_LIST_MST`/`_MASTER_MST`/`_REWARD_MST`/
  `_REWARD_ITEM_MST`, `F_LOGIN_*`/`F_LOGIN_REWARD_MST` (287),
  `F_DAILY_QUEST_*`/`F_DAILY_QUEST_REWARD_MST`.
- `F_EVENT_SHOP_MST`/`_LIMIT_MST` (event exchange shops),
  `F_LIMITED_SHOP_MST` (363).

## Rules (PARTIAL)

- **Weapon/armor categories:** type determines variance, damage type,
  equip restrictions; two-handed vs dual-wield mutually exclusive
  unless True Doublehand/Dual Wield abilities.
- **Equipment stats:** flat +% bonuses feed stat calc; enhance via
  `F_EQUIP_ENHANCE_MST`; sell via `F_EQUIP_SELL_MST`.
- **Accessoires/materia:** separate socket system; materia grants
  ability effects.
- **Items:** `F_ITEM_USE_MST` defines consumable effects (potions,
  tonics, ability-enhancers); `F_USE_ITEM_MST` usage constraints.
- **Gil:** standard currency from battles/quests; `F_GIL_*` tables.
- **Lapis:** premium currency — sources: objectives, events, IAP
  (original); Exvius cash-shop→Lapis = REMASTERED_ADAPTATION.
- **Energy:** `F_ENERGY_*`/`F_ENERGY_BONUS_MST` — stamina for
  missions; regen over time.
- **Friend Points:** `F_FRIEND_POINT_*` — summon currency.
- **Event currencies:** per-event tokens via `F_EVENT_SHOP_*` +
  `F_MISSION_DROP_MST`.
- **Exchange shops:** `F_EXCHANGE_SHOP_*` — token→unit/item, with
  `F_EXCHANGE_LIMIT_MST` purchase caps.
- **Inventory limits:** UNVERIFIED per-category caps.
- **Reward tables:** mission/objective reward tuples per V2.03
  grammar (`kind:id:count:rate`).

## Explicit UNVERIFIED

- Original IAP prices, lapis pack contents.
- Exchange shop token drop rates.
- Crafting success rates/fusion outcomes.
- Item shop stock rotation.
- Inventory cap values.

## Offline economy separation

- Original economy rules = ORIGINAL_RULE (where evidenced).
- Exvius lapis farming, repeatable objective rewards = REMASTERED.
- Any remastered balance = CUSTOM_EXTENSION, unapproved until V2.05/V2.26.
