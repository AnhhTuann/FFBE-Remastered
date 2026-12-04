# V2.03 — Story, World & Endgame Research

**Reference:** exvius-offline @ `34d9971`
**Evidence:** STORY-01/02, END-01/02

## 1. Story & World

### Đã xác nhận

- Story movies + town maps ship thành packs riêng versioned:
  `story-movies-003`, `story-town-maps-r37` (DATA_SUPPORTED).
- Dialogue/text: `text_decoded/` + `native-localized_texts` +
  `F_TEXT_*` tables; `apply_jp_content.py`/`audit_dialogue_dependencies.py`
  cho thấy dialogue dependencies được audit riêng.
- Exploration/world content **heavily repaired**: hàng chục script
  `repair_*_explorations.py` (modern, updated, route, web-princess,
  glaive-castle, world) + `field_scenarios`, `field_group_bindings`,
  `field_harvests`, `field_treasures` JSON → shipped tables một mình
  không đủ cho world playable (DATA_SUPPORTED).

### Chưa rõ

- Mức độ "restored" vs "original" của từng exploration — per-scenario
  provenance chưa audit.
- Story event unlock/replay flow chi tiết — server-side.

## 2. Endgame modes

`exvius_actions_modes.py` + modules riêng (SOURCE_CONFIRMED tồn tại):

| Mode | Module | Ghi chú |
|---|---|---|
| Arena | `exvius_arena.py`, `exvius_actions_arena.py` | colosseum_encounters/names JSON |
| Colosseum | `exvius_colosseum.py` | |
| Challenges | `exvius_challenges.py` | F_CHALLENGE_MST rows |
| Expeditions | `exvius_actions_expedition.py` | return-area validation vs saved expedition |
| Shops | `exvius_actions_shops.py`, `exvius_shop_catalogue.py` | permanent_shops.json, shop_rules.json |
| Fortuna/CoW | `exvius_fortuna.py`, fortuna_rewards.json | local score formulas |
| Field Treasures | `exvius_field_treasures.py`, field_treasures.json | |
| Tower/RM/Survival/Parade | trong actions_modes | shipped mission order / witnessed waves |
| Personal Glory | actions_modes | local formulas (backend retired) |
| Dark Visions | **không module riêng** | UNVERIFIED (END-02) — có thể qua generic mission path |
| Rafflesia/others | — | UNVERIFIED |

## 3. Nhận định

- Exvius Offline chứng minh **phần lớn endgame có thể chơi offline**
  với data recovered + repairs, nhưng độ trung thực từng mode khác
  nhau (local score formulas được disclaimed).
- Cho remaster: world/story content cần audit provenance từng pack;
  endgame modes nên reuse *table data* (F_CHALLENGE_MST, arena/colosseum
  encounter JSONs) chứ không reuse formulas khi chúng là authored.
