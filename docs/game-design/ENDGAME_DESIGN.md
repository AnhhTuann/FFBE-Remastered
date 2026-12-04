# Endgame & Auxiliary Systems Design

## Evidence status

Confirmed MSTs: F_CHALLENGE_MST 128,622 · F_SP_CHALLENGE_MST 1,468
· F_UNIT_SERIES_CHALLENGE_MST · F_GLORY_* (mission/gimmick/rank) ·
F_RB_* (SS/trade-board/bonus-rule — raid-battle-adjacent) ·
F_TROPHY_* · F_COMMUNITY_DUNGEON_MST · F_SG_TIME_DUNGEON_MST ·
F_MONSTER_DICTIONARY_MST (bestiary). Text-only: colosseum grade/
monster-group names. Absent: arena/colosseum/dark-vision/clash-of-
wills/expedition/tower/survival/parade/trial MSTs — server-side or
unacquired → all such modes are REMASTERED_ADAPTATION designs.

## Mode designs (all PROPOSED, REMASTERED_ADAPTATION unless noted)

| Mode | Basis | Offline adaptation |
|---|---|---|
| Trials/Chambers | challenge tables | sequential challenge stages, local unlock |
| Arena | none shipped | local ladder vs AI-built enemy parties; score = waves cleared + turns; NO fake leaderboard |
| Colosseum | text names only | boss-rush with per-boss best records |
| Dark Visions-style | absent | weekly-replacement boss rush w/ local score; labeled CUSTOM |
| Clash of Wills-style | absent | solo assault mode; no co-op claims |
| Expeditions | absent | idle timers on town assignments → resources |
| Tower modes | absent | escalating floor climb, per-floor rewards |
| Survival | absent | wave survival scoring |
| Parade | absent | escort/defense variant |
| Glory events | F_GLORY_* | event mode using glory missions/gimmicks/ranks |
| RB (raid-battle) | F_RB_* | raid event battles + trade board pieces |
| Beast board | F_BEAST_BOARD_* | companion progression board |
| Trophies | F_TROPHY_* | achievement-style collectible set |

## Rules

- Original scoring rules: UNAVAILABLE → all scores are
  REMASTERED_ADAPTATION; never claim original-server compatibility.
- Local leaderboards = personal bests only, stored in save.
- Reward integrity: endgame rewards via ledger idempotency.
