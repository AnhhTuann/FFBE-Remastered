# V2.03 — Save Game & Offline Reliability Research

**Reference:** exvius-offline @ `34d9971`
**Evidence:** SAVE-01…04

## 1. Kiến trúc save (SOURCE_CONFIRMED)

Hai lớp:

1. **Server-side player state** — `player_state.py`:
   - Per-slot JSON trong `state/` (`state.json` mặc định, `<name>.json`
     slots; `--state <name>`).
   - `SCHEMA_VERSION = 2`; v1 file được migrate; schema mismatch →
     **start FRESH** (documented).
   - Modes: `live` (mutate + autosave), `ephemeral` (in-memory only),
     `frozen` (read-only replies); overlay `--set` revert sau autosave,
     chỉ `--state-save` giữ.
   - "Derived never stored": NRG cap, unit stats… tính lại từ MST.
   - `save()` = `json.dump(_serialise(...), indent=1)` — **không thấy
     atomic rename/fsync** trong phần đã đọc (SAVE-04 UNVERIFIED).
   - `STATE_LOCK` (RLock) serialize mọi mutation; autosave khi reply
     mutate (`_handle` → save_state).

2. **Client-side** — `shared_prefs/gamedata.xml`: resource-version
   registry (`keyF_*` → version int) quyết định client fetch bảng MST
   nào; `push_client_cache.py` merge có backup checksum; các activity
   `SaveSlots`/`SaveTransfer`/`SaveRestart` quản lý slot/export/import.

## 2. Reliability & edge cases đã ghi nhận

- New Game xóa test seeds (ticket 180) — fixture/player isolation.
- Overlay/preset không bake vào slot (chỉ `--state-save`).
- Season hot-reload (`reload_season_if_changed`) reassign SEASON —
  in-memory, không persist.
- `exvius_repeat` attempt ledger: `{'mid','sequence','status'}` —
  pending attempt chặn duplicate completion; **không có client nonce**
  → delayed retry ambiguity (documented limitation).
- Raid daily-fragment: attempt phải `status=pending` + đúng mission +
  chọn đúng 1 fragment character — validation khá chặt.
- Uninstall app = mất save (README warning) → save nằm trong app data.

## 3. Local time

- Daily login dùng **local save date** (README); season `login_month`
  derive từ season key `YYYY-MM`; event gate window = epoch env
  (1577836800 → 4102444800 = luôn mở trong profile mặc định).
- Không có server-time authority → clock manipulation về mặt lý
  thuyết possible (HYPOTHESIS — không thấy chống chepat trong code đã đọc).

## 4. Khuyến nghị cho Godot save architecture (V2.06+)

- **PRESERVE:** derived-not-stored; per-slot versioned JSON; schema
  version + migration; mutation→autosave; test-fixture isolation.
- **ADAPT:** atomic write (temp+rename+fsync) — Exvius không chứng
  minh được; checksum manifest per save; backup rotation.
- **ADAPT:** idempotency tokens cho repeatable rewards (khắc phục
  nonce limitation của Exvius).
- **RESEARCH_REQUIRED:** client shared_prefs registry tương đương trong
  Godot không cần thiết nếu ta kiểm soát cả data lẫn logic.
