# Gacha System Design — SM01–SM04

**SM01 (OWNER_CONFIRMED):** Standard, ticket, EX, friend point and
other summon pools — versioned group identity, eligible units,
recorded rates.
**SM02:** Limited, step-up, guaranteed/pity, historical banner
rules — rates/steps/guarantees explicit; unverified flagged.
**SM03:** Lapis, gil, tickets, energy, mode resources — no negative
balances; offline earn/spend recorded.
**SM04:** Duplicate handling, unit exchange, coin/token shops —
correct transactions, idempotent exchanges.

## Evidence status

- Retail rates/pools/pity: **UNAVAILABLE in acquired sources**
  (server-transmitted, never shipped — V2.03/V2.04).
- Structure: F_GACHA_STORE_MST 1,420 · F_GACHA_DETAIL_EXTRA_MST
  606 · F_GACHA_SELECT_UNIT_MST 234 · F_GACHA_SELECT_PRISM_MST ·
  F_GACHA_EFFECT_PATTERN/BLOCK/WHEEL_MST · F_TEXT_GACHA*.
- Elvlin catalogue/community rates = REMASTERED_ADAPTATION, never
  labeled original.

## Banner record schema (PROPOSED)

```
Banner {
  id, region(GL|JP|CUSTOM), era, identity_name,
  pool_type: standard|rare|ticket|ex|friend_point|limited|
            featured|collab|historical|step_up|guaranteed|custom,
  currency, cost, start/end_original (nullable, historical only),
  availability_policy: always|event_center|manual_unlock,
  featured_units[], eligible_pool_ref, rate_provenance:
    original_verified|community_observed|remastered_authored|
    custom_authored,
  rates {unit_id: weight} | rate_table_ref,
  step_up_rules[], guarantee_rules[], pity_policy,
  selector_allowed, history_tag, version
}
```

Historical identity and original rates are SEPARATE fields;
`rate_provenance` is mandatory. Unverified rates display
"community-reported" badge, never "official".

## Pool types (SM01)

Standard / rare / ticket / EX / friend-point / collab / seasonal /
anniversary / custom — each maps to Banner.pool_type; eligibility
from unit tags + region.

## Step-up & pity (SM02)

- Step-up: per-pull cost/rate overrides per step index (F_GACHA
  step-like config; original thresholds UNVERIFIED → PROPOSED
  configurable, owner-approved values in OWNER_DECISIONS).
- Pity: configurable counter per banner family (e.g., guarantee
  rare+ after N pulls) — REMASTERED_ADAPTATION, not claimed
  original.
- Guaranteed/selector summons: F_GACHA_SELECT_UNIT_MST/PRISM_MST
  structure evidenced; exact rules PARTIAL.

## Duplicates & exchanges (SM04)

- Duplicate unit → shard/currency conversion (rate REMASTERED).
- Coin/token shops: summon coins earned per pull → exchange shop
  (F_STORE_ITEM_MST/F_EXCHANGE_SHOP_ITEM_MST structure).
- All transactions via ledger with idempotency keys; double-click
  protection; history log (summon history screen).

## Currencies (SM03)

Lapis (premium-equivalent, earnable offline), gil, tickets, energy,
friend points, event tokens, summon coins — earn/spend ledger;
no negative balances enforced at transaction layer.

## Drop Rates viewer

Per-banner panel showing pool weights with provenance badges;
community rates labeled; custom rates labeled CUSTOM.

## RNG & safety

Seeded RNG per summon batch; seed+banner version recorded in save;
no real-money path exists in build.
