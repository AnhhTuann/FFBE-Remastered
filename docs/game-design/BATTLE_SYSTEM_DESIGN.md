# Battle System Design

Evidence: V2.04 COMBAT_MATHEMATICS / BATTLE_FLOW_AND_EFFECTS /
CHAIN_AND_FRAME_TIMING / ENEMY_AI / TABLE_RECONCILIATION.

## Architecture (PROPOSED)

- Deterministic sim core (fixed-point or seeded RNG), separate from
  presentation. Rule profiles: `{region: GL|JP, era: pre|post-rework}`.
- Action queue → resolution → chain-window tracker → settlement →
  reward transaction boundary.
- RNG: seeded per battle; replayable; recorded in save for
  verification (SM03-adjacent integrity).

## Confirmed-data foundation

F_ABILITY_MST 185,084 · F_EFFECT_MST 35,341 · F_EFFECT_GROUP_MST
58,099 · F_CHAIN_FAMILY_MST 30 + DETAIL 13,787 · F_FIELD_EFFECT_MST ·
F_AI_MST 99,936 · F_MONSTER_SKILL_SET_MST 10,396 ·
F_MONSTER_DICTIONARY_MST 3,320 · F_MORALE_*_RULE_MST ·
F_PROCESS_TYPE/ PASSIVE_TYPE_MST · F_ENCOUNT_FIELD_MST.
Absent: mission-phase/battle-lottery/monster-parts tables →
encounter composition needs V2.07 decode or REMASTERED design.

## Formulas — status per V2.04

| Family | Status | Rule |
|---|---|---|
| Physical | PARTIAL | ATK²/DEF_eff × chain of modifiers; FinalVariance 0.85–1.0 |
| Magical | PARTIAL | MAG²/SPR_eff same chain |
| Hybrid/fixed/evoke/jump | UNVERIFIED | provisional rules required |
| Healing | UNVERIFIED | MAG-based, constants pending |
| Chain | PARTIAL | base cap 4.0, increasable; window per hit frame |
| Crit | PARTIAL | ×1.5, base 10% cap 70% |

## Provisional remastered rules (explicit, pending owner approval)

- PR-DMG-01: hybrid = weighted MAG/ATK 50/50 pre-mitigation.
- PR-DMG-02: fixed damage = flat value ignoring DEF/SPR, still
  affected by general mitigation only.
- PR-DMG-03: evoke/jump = normal-attack formula × dedicated
  multiplier slot (jump base cap 9).
- PR-DMG-04: heal = MAG²/SPR_eff-style mirror with ally targeting;
  constants TBD in V2.07.
- PR-EFF-01: unknown effect code → logged + treated as
  STATUS_UNKNOWN (visible diagnostic), never silent no-op.
- PR-AI-01: enemy picks highest-priority available action from
  F_AI_MST tree; conditions decoded per V2.07.

## Turn lifecycle (PROPOSED)

initiative by speed → turn-start triggers (regen/doom/gauge) →
player/enemy action → reactions (counter/cover/provoke) →
turn-end triggers → chain window bookkeeping → victory check →
settlement transaction.

## Timing separation

Gameplay hit-frames (chain windows, damage ticks) are sim-time;
cast/animation frames are presentation-time driven by decoded
metadata (V2.08). They must not share constants.

## Determinism & transactions

- Seed recorded; same seed+inputs → same outcome (test spec TS-*).
- Rewards granted once via ledger idempotency keys (SM04).
- Defeat → retry same encounter, no state loss.
