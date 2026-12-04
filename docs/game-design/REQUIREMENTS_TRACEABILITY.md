# Requirements Traceability Matrix

Owner requirements (exact, OWNER_REQUIREMENTS.md) → design doc →
evidence → milestone → acceptance.

| Req | Requirement (summary) | Design doc | Evidence | Milestone | AC |
|---|---|---|---|---|---|
| SM01 | Standard/ticket/EX/FP/other pools; versioned groups, eligible units, recorded rates | GACHA_SYSTEM_DESIGN | F_GACHA_STORE_MST 1,420; rates UNAVAILABLE | V2.17 | AC-GACHA |
| SM02 | Limited/step-up/guarantee/pity/historical; flagged unverified | GACHA_SYSTEM_DESIGN | structure PARTIAL; values PROPOSED | V2.17 | AC-GACHA |
| SM03 | Lapis/gil/tickets/energy/mode resources; no negative; recorded | OFFLINE_ECONOMY_DESIGN, SAVE_SYSTEM_DESIGN | currency tables absent→remastered | V2.19/V2.23 | AC-ECON |
| SM04 | Duplicates, unit exchange, coin/token shops; idempotent | GACHA_SYSTEM_DESIGN, SAVE_SYSTEM_DESIGN | F_EXCHANGE_SHOP_ITEM_MST 47; ledger design | V2.17 | AC-GACHA |
| EV01 | Historical dates/region/reruns/versions | EVENT_CENTER_DESIGN | metadata-only storage | V2.20 | AC-EVENT |
| EV02 | Collab units/forms/skills/gear/VC/banners/events/rewards; per-collab rights | EVENT_CENTER_DESIGN | collab evidence partial | V2.20 | AC-EVENT |
| EV03 | Raid/exploration events, summons, rewards, exchange; offline integrity | EVENT_CENTER_DESIGN | raid tables absent→packs | V2.20 | AC-EVENT |
| EV04 | King Mog/farming currency; valid drops, exchange, no double-claim | EVENT_CENTER_DESIGN, OFFLINE_ECONOMY_DESIGN | ledger idempotency | V2.20 | AC-EVENT |
| EV05 | Story/wave/challenge/mission events replayable | EVENT_CENTER_DESIGN, STORY_AND_WORLD_DESIGN | F_STORY_EVENT_MST, F_CHALLENGE_MST | V2.21 | AC-EVENT |
| EV06 | Seasonal events per-region evidence/exclusivity/rewards | EVENT_CENTER_DESIGN | F_SEASON_EVENT_* family | V2.20 | AC-EVENT |
| EV07 | Anniversary/login/special/limited; historical metadata + offline adapt | EVENT_CENTER_DESIGN | F_LOGIN_BONUS_* sparse | V2.20 | AC-EVENT |
| EV08 | Event Center manual unlock/replay; browse/search; no server | EVENT_CENTER_DESIGN | local policy design | V2.20 | AC-EVENT |
| EV09 | Full collab inventory, not just popular | EVENT_CENTER_DESIGN | coverage metric tracked | V2.20 | AC-EVENT |
| EV10 | Custom namespace, validated packs | CONTENT_REQUIREMENTS, EVENT_CENTER_DESIGN | custom_* prefix + validator | V2.06 | AC-CONTENT |

## V2.04 mechanics → design linkage

27 registry mechanics each map to a design doc; PARTIAL formulas
→ PR-* provisional rules (BATTLE_SYSTEM_DESIGN); UNVERIFIED/
UNAVAILABLE → RESEARCH_REQUIRED or PROPOSED-with-flag.
See `docs/v2/research/original-ffbe/mechanics_registry.json`.
