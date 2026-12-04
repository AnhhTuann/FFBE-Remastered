# V2.04 — Enemy AI & Encounters

Registry: MEC-AI-01, MEC-ENCOUNTER-01. Verification: PARTIAL for
structure (VERIFIED table presence; AI semantics PARTIAL).

## 1. Data chain (VERIFIED presence)

```
F_MISSION_PHASE_MST → F_MISSION_GROUP_MST / F_MISSION_MONSTER_MST
  → F_MONSTER_PARTS_MST → F_MONSTER_MST (stats) + F_MONSTER_SKILL_MST
  + F_AI_MST / F_AI_PARAM_MST / F_AI_PARAM_MST_MASTER
```

Counts (aEnigmatic GL): `F_AI_MST` 99,936, `F_AI_PARAM_MST` 1,075,952,
`F_MONSTER_PARTS_MST` 9,890, `F_MONSTER_SKILL_MST` 59,153,
`F_MISSION_PHASE_MST` 33,642.

- `F_BATTLE_LOTTERY_MST`/`F_BATTLE_LOTTERY_GROUP_MST`: encounter
  composition tables (V2.03 confirmed JP battle-oracle uses this chain).
- `F_MISSION_DROP_MST`/`F_MISSION_MONSTER_MST`/`F_MISSION_PHASE_DROP_MST`:
  drop tables.
- `F_GAUGE_EVENT_MST`/`F_GAUGE_MST`: break gauge mechanics for raids.

## 2. AI model (PARTIAL)

- `F_AI_MST` rows define scripted decision trees; `F_AI_PARAM_MST`
  = parameterized conditions (HP thresholds, turn counts, status
  checks); `_MASTER` = shared presets.
- `F_MONSTER_SKILL_MST` links monsters to abilities; skill selection
  by AI tree, weighted random (`F_RANDOM_SKILL_MST` 574 rows).
- Boss scripts: phase transitions via `F_MISSION_PHASE_*` rows +
  AI conditions; status-immunity lists in monster/ability rows.

## 3. Encounter spec example (synthetic, for V2.05+)

```
Encounter {
  phase_id, enemy_group, preemptive: bool,
  break_gauge_max?, victory: all_enemies_dead | turns<=N | boss_hp<=0
}
Monster { parts_ref, stats, skills:[{ai_param_id}],
          immunities:[...], drop_table_ref }
```

Expected AI example: "boss uses skill B when HP<50% and turn%3==0"
— encodable via AI_PARAM condition rows; exact condition grammar
PARTIAL pending V2.07 token mapping.

## 4. Original vs reconstructed

- Original: server-side battle lottery resolution (GL) / client
  oracle chain (JP) per V2.03.
- Exvius reconstruction: `ffbe_battle_content`/`restore_battle_*`
  scripts; solo-raid authored HP — **REMASTERED_ADAPTATION**.
- Community raid/boss datasets (aEnigmatic) = DATA_SUPPORTED for
  table presence, semantics PARTIAL.

## 5. Gaps → V2.07/V2.05

- Token-level AI condition grammar (needs field decode).
- Exact phase-transition triggers & break-gauge rules.
- Drop-table probability encoding.
