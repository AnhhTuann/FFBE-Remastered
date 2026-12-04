# Offline Economy Design — SM03

**SM03 (OWNER_CONFIRMED):** Lapis, gil, tickets, energy and
mode-specific resources — no negative balances; offline earn/spend
recorded.

## Currencies

| Currency | Sources (PROPOSED) | Sinks |
|---|---|---|
| Lapis | story milestones, achievements, repeatable objectives (Exvius-style reference), events, login | summons, rare shop, energy refills |
| Gil | battles, quests, selling items | shops, crafting, upgrades |
| Energy | time regen + items | mission attempts |
| Tickets | events, achievements | ticket summons |
| Friend Points | daily-style objectives | FP summons |
| Event tokens | event stages | event exchange shops |
| Summon coins | per-pull | coin exchange shop (SM04) |
| Awakening/enhancement mats | dungeons, events, crafting | progression |

## Rules

- Transaction ledger: every earn/spend writes `{type, amount,
  balance_after, ref_id, timestamp, idempotency_key}`.
- No negative balances: spend rejected atomically before mutation.
- Repeatable rewards: replayable missions may re-grant farmable
  currencies (intentional); one-time rewards keyed by ledger —
  prevents accidental duplication while preserving farming.
- Daily/weekly activities: local-date buckets (owner timezone
  setting); rollover grants once per bucket (idempotent).
- Login rewards: F_LOGIN_BONUS_* structure sparse → PROPOSED
  calendar-based reward table, flagged REMASTERED_ADAPTATION.
- Elvlin repeatable-Lapis-objectives evaluated as reference
  (V2.03): adopt pattern, not values — values REMASTERED, tuning V2.26.

## Balance status

All numeric rates PROPOSED pending V2.26 economy tuning; none are
original-verified (original IAP/shop data unavailable).
