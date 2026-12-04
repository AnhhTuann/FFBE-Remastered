# V2.04 — Future Test Specifications (Data-Driven, Synthetic)

All specs use project-owned synthetic inputs — NO restricted game
content in committed fixtures. Expected results derive ONLY from
documented rules; unsupported rules stay `pending`.

## Format

Each spec: `{id, subsystem, given, when, then, rule_ref, status}`
`status`: `ready` (rule VERIFIED/PARTIAL with formula) or
`pending` (rule UNVERIFIED — spec describes intent only).

## ready — damage core (MEC-DMG-01/02/03)

| id | given | when | then | status |
|---|---|---|---|---|
| TS-DMG-01 | ATK=500, DEF_eff=200, Mod=2, FV=0.925, WV=1, LC=1, WAC=1, Mult=1 | phys hit | DMG≈2312.5 (rounding pending) | ready* |
| TS-DMG-02 | DEF_eff halves | same | DMG doubles | ready |
| TS-DMG-03 | Mult=0.5 (resist) | same | DMG halves | ready |
| TS-DMG-04 | crit procs | normal attack | ×1.5 before variance | ready |
| TS-DMG-05 | self-attack | party hits own | ÷10 | ready |

*TS-DMG-01 pending rounding rule → split into floor/round variants
when rule confirmed.

## ready — stats/effects

| id | subsystem | rule | status |
|---|---|---|---|
| TS-STAT-01 | stats | final=(base×growth+equip)×(1+passive%+buff%) per MEC-STAT-01 | ready (order PARTIAL) |
| TS-EFF-01 | buffs | same-stat strongest-wins vs additive — per-effect | pending |
| TS-EFF-02 | barriers | absorb before HP | pending |
| TS-EFF-03 | dispel | removes buffs not debuffs | pending |

## ready — chain (MEC-CHAIN-01)

| id | rule | status |
|---|---|---|
| TS-CHAIN-01 | chain bonus caps at base 4.0, increasable per rule profile | ready |
| TS-CHAIN-02 | hit outside window breaks chain | ready |
| TS-CHAIN-03 | elemental chain requires same element | ready |
| TS-CHAIN-04 | accumulation curve per level | pending |
| TS-CHAIN-05 | per-ability hit/cast frame tables | pending (V2.07/V2.08) |

## ready — progression/economy

| id | rule | status |
|---|---|---|
| TS-PROG-01 | stats derived not stored (V2.03) | ready |
| TS-PROG-02 | duplicate→shard conversion | pending |
| TS-PROG-03 | TMR unlock at trust threshold | pending |
| TS-ECON-01 | exchange shop purchase caps via F_EXCHANGE_LIMIT_MST | ready (structure) |
| TS-ECON-02 | lapis sources = objectives+events (original) | ready |

## pending — combat depth

| id | rule | status |
|---|---|---|
| TS-DMG-06 | hybrid damage stat weighting | pending |
| TS-DMG-07 | evoke/jump dedicated formulas | pending |
| TS-DMG-08 | fixed damage formula | pending |
| TS-DMG-09 | healing formula constants | pending |
| TS-DMG-10 | level correction table values | pending |
| TS-DMG-11 | weapon variance per type | pending |
| TS-DMG-12 | rounding order per step | pending |
| TS-AI-01 | AI condition grammar (HP%/turn/status) | pending (V2.07) |
| TS-AI-02 | phase transition triggers | pending |
| TS-AI-03 | break gauge rules | pending |
| TS-GACHA-01 | any retail rate/guarantee/pity | pending — UNAVAILABLE |
| TS-EVENT-01 | first-clear vs repeat rewards | pending |
| TS-EVENT-02 | event currency drop rates | pending |

## Notes

- `ready` specs may still carry PARTIAL sub-rules flagged inline.
- All `pending` specs explicitly name the blocker (token mapping,
  server-transmitted data, era table).
- No expected value invented; where formula PARTIAL, spec lists
  the derivation chain instead of a number.
