# V2.03 — Character & Progression Research

**Reference:** exvius-offline @ `34d9971`
**Evidence:** PROG-01…03, DATA-04

## 1. Nguyên tắc nền (SOURCE_CONFIRMED)

`player_state.py`: **"a value that can be derived is never stored"** —
NRG cap derive từ `F_TEAM_LV_MST`, unit stats derive từ `F_UNIT_MST`.
State chỉ giữ mutations. Đây là design pattern đáng học cho save
architecture của remaster.

## 2. Acquisition & roster

- `ffbe_player.py`: roster management — favourite/storage/sell/fusion,
  mailbox, login calendar, switch container, home badges, diamond
  balance. Unit rows chiếu từ `UserUnitInfo` groups.
- Duplicate handling: fusion/sell flows tồn tại; exact dupe rules
  server-side — chi tiết field-level chưa audit (UNVERIFIED).
- `offline_menu.py::new_game`: xóa test fixture seeds (ticket 180) —
  fresh save sạch.

## 3. Progression tables được phục vụ

| Hệ thống | Bảng nguồn | Evidence |
|---|---|---|
| Unit stats/level | `F_UNIT_MST.ndjson` (key `UNIT_KEY`), `F_UNIT_GROW_MST` (chưa wired) | player_state.py |
| Awakening/NV/EX | `F_UNIT_EX_BONUS_MST`, `F_UNIT_SERIES_NV_PIECE_MST`, `F_SUBLIMATION_RECIPE_MST`, `F_UNIT_SERIES_LV_ACQUIRE_MST`, `F_UNIT_SERIES_POWER_UP_POINT_MST` | _load_ndjson restored list |
| Vision Cards | `F_VISION_CARD_MST.ndjson`; `nv_vision_cards.json` + `build_nv_vision_cards.py` (default card per NV) | PROG-03 |
| Abilities | `F_ABILITY_MST`, `F_ABILITY_EXPLAIN_MST` (+ JP text restore khi text gốc JP/test) | player_state.py |
| Items | `F_ITEM_MST.ndjson` (`ITEM_KEY`) | player_state.py |
| Shops | `F_SHOP_MST.ndjson` (`SHOP_ID_TOKEN`) | player_state.py |
| Switches | `F_SWITCH_MST.ndjson` | player_state.py |
| Resource maps | `F_RESOURCE_MAP_MST`, `F_RESOURCE_MAP_VERSION_MST_LOCALIZE`, `F_MAP_EXT_RESOURCE_MST` | player_state.py |

## 4. Cơ chế "restored rows" (DATA-04, SOURCE_CONFIRMED)

`_load_ndjson` + `restored_master`: khi bảng GL shipped thiếu rows so với
lineage JP/original, engine **merge in-memory** các restored rows (không
sửa file gốc). Identity key theo `restored['key']` hoặc full-row JSON.
→ Đây là overlay ở row-level; giải thích vì sao GL client chơi được
content JP-only.

## 5. Điểm chưa rõ

- Trust Master / Super Trust Master rewards: `trust-reward-ids-r38/r39`
  packs tồn tại trong data; server-side grant logic chưa xác nhận
  (UNVERIFIED — cần trace endpoint).
- Latent abilities, ability enhancement materials: bảng có trong
  aEnigmatic/DanUgore data; Exvius Offline coverage chưa audit.
- Esper progression: chưa thấy module riêng; UNVERIFIED.
- Level cap / break-through: `F_DEFINE_MST` patched rows
  (BREAK_THROUGH_*) phục vụ survival mode — evidence define-table
  patching nói chung.
