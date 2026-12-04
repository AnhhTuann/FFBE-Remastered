# V2.03 — Offline Services Research (Online→Offline Adaptation)

**Reference:** exvius-offline @ `34d9971` (v0.1.93, data r39)
**Evidence:** SVC-01…06, OWN-01/02

Mỗi subsystem được gắn nhãn: **DOCUMENTED** (README/docstring),
**SOURCE_CONFIRMED** (code), **DATA_SUPPORTED** (data files),
**HYPOTHESIS**, **UNVERIFIED**.

## 1. Ma trận thích ứng

| Subsystem | Original FFBE | Exvius Offline | Status | Remaster note |
|---|---|---|---|---|
| Account/session | Google/PGS login + billing | Smali neutered; no account; single local player | SOURCE_CONFIRMED (ARCH-05) | REDESIGN: local profile, no auth |
| Player state | Server-authoritative | `player_state.py` JSON slot, SCHEMA_VERSION=2, modes live/ephemeral/frozen | SOURCE_CONFIRMED | ADAPT schema principles |
| Inventory/items | Server inventory | Derived projection + mutation ops; derived values never stored | SOURCE_CONFIRMED (PROG-01) | PRESERVE principle |
| Quest completion | Server validates | Client reports; server records via exvius_repeat attempt ledger | SOURCE_CONFIRMED | RESEARCH_REQUIRED fidelity |
| Reward distribution | Server rolls | `exvius_rewards.py` parses native reward tuples; authored reward JSONs | DATA_SUPPORTED | — |
| Energy (NRG) | Server cap | Derived from `F_TEAM_LV_MST`; never stored | SOURCE_CONFIRMED | PRESERVE derivation |
| Summon requests | Server gacha | `ffbe_gacha.py` server-authoritative pull over authored/community pools | SOURCE_CONFIRMED | ADAPT (see GACHA doc) |
| Event availability | Server window | `exvius_events.py` policy file + season selector + permanent flag | SOURCE_CONFIRMED | REDESIGN (Event Center) |
| Raid progression | Shared server HP | `exvius_raid_progress.py`: shared budgets authored for solo; personal targets kept | SOURCE_CONFIRMED | ADAPT pacing |
| Daily login | Server calendar | `login_calendar.json` + local save date | DOCUMENTED | ADAPT |
| Date/time | Server time | Local device date (README) | DOCUMENTED | ADAPT |
| Save consistency | Server checkpoint | Per-slot JSON + client shared_prefs registry; autosave on mutation | SOURCE_CONFIRMED | ADAPT |
| Friends | Server social | `ffbe_friends.py` exists (offline friends?) | DATA_SUPPORTED | UNVERIFIED depth |
| Update compatibility | CDN versioning | `data/latest.json` manifest + minAppVersionCode + pack sha256 | SOURCE_CONFIRMED | ADAPT |

## 2. Chi tiết quan trọng

### 2.1 Lapis farming (SVC-02, SOURCE_CONFIRMED)

`exvius_repeat.py`: chỉ **Lapis objectives** được trả lại khi replay quest
(repeatable); mọi first-clear reward khác (equipment, units, tickets)
giữ one-time. Idempotency boundary = "mission-load → one completion"
vì client không gửi attempt nonce → delayed identical End request không
phân biệt được với replay hợp lệ. **Bài học:** offline economy cần
idempotency token hoặc chấp nhận edge case.

### 2.2 Raid solo (SVC-03, SOURCE_CONFIRMED)

`exvius_raid_progress.py`: boss stats/battle stats/personal point
targets **giữ nguyên**; chỉ shared HP budget và target số lần clear được
*author* cho solo. Personal rewards decode từ native damage report +
boss HP do server phục vụ. → Nguyên tắc: giữ nguyên per-player math,
chỉ chỉnh shared-progress pacing.

### 2.3 Special modes (SVC-04, SOURCE_CONFIRMED)

`exvius_actions_modes.py`: Tower/RM theo shipped mission order; Survival
giữ wave counts đã witness; **Personal Glory & Clash of Wills dùng
công thức local** (clear/damage/gimmick) vì backend score gốc đã retire
— author disclaims "no retail score accuracy claimed". CoW Fortuna
choices từ "published original base rates".

### 2.4 Cash shop → Lapis (SVC-05, DOCUMENTED)

Bundles trả phí thật đổi sang giá Lapis; bundle 2,000 Friend Points =
100 Lapis. → Offline economy đơn giản hóa: mọi sink dùng soft currency.

### 2.5 Season/profile (SVC-06, SOURCE_CONFIRMED)

`exvius_offline.py::profile_environment` map user choice → env vars:
`GACHA_CATALOGUE=1`, `GACHA_COMMUNITY=1`, `GACHA_STANDARD`, `LAPIS_AWARD=1`,
`GACHA_ONLY`/`GACHA_CAMPAIGN`, `EVENT_GATE_AREAS` + window epoch.
Guard: "missing events cannot be invented" — explicit area IDs bắt buộc.

## 3. Điều chưa rõ / rủi ro

- Độ trung thực của quest-completion validation (client tự báo kết quả;
  server tin tưởng ở mức nào?) — HYPOTHESIS: server re-validate một phần
  qua challenge/mission tables nhưng không chứng minh được chống cheat.
- Friends (`ffbe_friends.py`, `friends.yaml`) — phạm vi offline chưa rõ.
- Event unlock persistence keys — chỉ biết policy file version=1.
