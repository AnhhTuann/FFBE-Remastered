# V2.04 — Mechanics Evidence Index

Registry: `mechanics_registry.json` (same directory) — 19 mechanics,
validated by `tools/research/mechanics_registry.py`.

Query examples:

```bash
python3 tools/research/mechanics_registry.py stats
python3 tools/research/mechanics_registry.py validate
python3 tools/research/mechanics_registry.py query --verification PARTIAL
python3 tools/research/mechanics_registry.py query --subsystem gacha
python3 tools/research/mechanics_registry.py query --text "chain"
```

## Mechanic index (id → doc → verification)

| id | subsystem | verification | doc |
|---|---|---|---|
| MEC-STAT-01 | stats | PARTIAL | COMBAT_MATHEMATICS |
| MEC-DMG-01 | damage-physical | PARTIAL | COMBAT_MATHEMATICS |
| MEC-DMG-02 | damage-magical | PARTIAL | COMBAT_MATHEMATICS |
| MEC-DMG-03 | damage-multipliers | PARTIAL | COMBAT_MATHEMATICS |
| MEC-EFF-01 | effects | PARTIAL | BATTLE_FLOW_AND_EFFECTS |
| MEC-CHAIN-01 | chain | PARTIAL | CHAIN_AND_FRAME_TIMING |
| MEC-LB-01 | limit-burst | PARTIAL | LIMIT_BURST_AND_NEO_VISION |
| MEC-NV-01 | neo-vision/brave-shift | PARTIAL | LIMIT_BURST_AND_NEO_VISION |
| MEC-AI-01 | enemy-ai | PARTIAL | ENEMY_AI_AND_ENCOUNTERS |
| MEC-ENCOUNTER-01 | encounters | PARTIAL | ENEMY_AI_AND_ENCOUNTERS |
| MEC-PROG-01 | progression | PARTIAL | CHARACTER_PROGRESSION |
| MEC-PROG-02 | duplicates/trust | PARTIAL | CHARACTER_PROGRESSION |
| MEC-PROG-03 | awakening | PARTIAL | CHARACTER_PROGRESSION |
| MEC-EQUIP-01 | equipment | PARTIAL | EQUIPMENT_ITEMS_AND_ECONOMY |
| MEC-ECON-01 | economy | PARTIAL | EQUIPMENT_ITEMS_AND_ECONOMY |
| MEC-GACHA-01 | gacha-structure | PARTIAL | HISTORICAL_GACHA_MECHANICS |
| MEC-GACHA-02 | gacha-rates | UNVERIFIED | HISTORICAL_GACHA_MECHANICS |
| MEC-GACHA-03 | gacha-guarantees | UNAVAILABLE | HISTORICAL_GACHA_MECHANICS |
| MEC-EVENT-01 | events | PARTIAL | HISTORICAL_EVENT_MECHANICS |
| MEC-EVENT-02 | event-schedules | UNVERIFIED | HISTORICAL_EVENT_MECHANICS |
| MEC-EVENT-03 | collaborations | PARTIAL | HISTORICAL_EVENT_MECHANICS |
| MEC-STORY-01 | story-world | PARTIAL | STORY_WORLD_AND_ENDGAME |
| MEC-ENDGAME-01 | endgame | PARTIAL | STORY_WORLD_AND_ENDGAME |
| MEC-GLJP-01 | regional-diff | PARTIAL | GL_JP_MECHANICS_DIFFERENCES |
| MEC-SAVE-01 | save | PARTIAL (REMASTERED_ADAPTATION) | RESEARCH_METHODOLOGY |
| MEC-ECO-02 | offline-economy | PARTIAL (REMASTERED_ADAPTATION) | EQUIPMENT_ITEMS_AND_ECONOMY |
| MEC-CUSTOM-01 | custom-content | UNVERIFIED (CUSTOM_EXTENSION) | HISTORICAL_EVENT_MECHANICS |

## Source classes used

- **Shipped data:** aEnigmatic GL/JP, DanUgore, Elvlin rev39,
  DaddyRaegen — table presence VERIFIED; field semantics PARTIAL
  (obfuscated tokens).
- **Community mechanics:** exvius.fandom.com Mechanics,
  altema.jp worked examples — formula structure PARTIAL.
- **V2.03 Exvius research:** original-vs-adapted separation —
  REMASTERED_ADAPTATION claims excluded from ORIGINAL_RULE.
- **UNAVAILABLE:** retail gacha rates/pity (server-transmitted).

## Independence note

Community formula sources (fandom, altema, ffbeEquip) derive from
the same underlying datamined observations — counted as ONE
evidence class, not independent confirmations.
