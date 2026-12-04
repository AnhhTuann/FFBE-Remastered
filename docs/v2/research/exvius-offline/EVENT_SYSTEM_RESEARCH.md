# V2.03 — Event System Research (HIGH PRIORITY)

**Reference:** exvius-offline @ `34d9971`
**Evidence:** EVT-01…05, OWN-02
**Owner requirements:** EV01–EV10 (Event Center riêng — KHÔNG thay bằng Vortex)

## 1. Vortex là gì (SOURCE_CONFIRMED)

`event_archive.py`: "Browse recovered Vortex content without changing
mission progress or rewards." Groups: `all / permanent / season1–4 /
collaborations / other`. `event_archive.json` là document tĩnh.

→ Vortex = **browser/selector** trên content đã recovered, không phải
event engine mới. Availability được điều khiển bởi:

- `exvius_events.py`: policy file `state/exvius_events.json` v1 —
  explicit `areas` (numeric IDs) + `permanent` bool; "missing events
  cannot be invented" (areas rỗng = disable added tiles).
- `exvius_offline.py`: `EVENT_GATE_AREAS` + `EVENT_GATE_WINDOW_START/
  END` epoch env; profile bắt buộc explicit area IDs.
- `season.py`: season selector — facets gacha_campaign, badges,
  open.switches, login_month, login_bonus, home_icons/events/notices.

## 2. Content event đến từ đâu

| Nguồn | Evidence | Độ tin cậy |
|---|---|---|
| Shipped tables | F_STORY_EVENT_MST (10,782), F_MAP_EVENT_MST (5,475), F_DUNGEON_MST (9,752), F_BANNER_MST... | DATA_SUPPORTED (V2.02) |
| Reconstructed | `restore_omitted_global_events.py`, `omitted_global_event_sources.json`, `event_banner_tree.json`, `event_battles.json`, `event_encounters.json`, `native_event_banner_sources.json` | mixed — một phần authored |
| Repairs | `story_event_repairs.json`, `story_reward_repairs.json`, `quest_chain_repairs.json`, `quest_recipe_repair.json` | mixed |
| Raid events | `raid_archive.json`, `raid_rewards.json`, `raid_summon_*`, `build_raid_archive.py`, `build_global_raid_summons.py` | mixed |
| JP content | `apply_jp_*` scripts + packs (kira-event, mitra-*, nv-fragment-table) | mixed |

## 3. Theo từng owner requirement

| Req | Exvius Offline coverage | Ghi chú |
|---|---|---|
| EV01 historical dates/reruns | Seasons nhóm theo thời gian; rerun = permanent replay | PARTIAL semantics |
| EV02 collaborations | kira-event pack, collab season group, apply_jp_event_* | DATA_SUPPORTED |
| EV03 raids | raid_archive/raid_summon/raid_progress; solo adaptation | SOURCE_CONFIRMED |
| EV04 King Mog | V2.02 evidence: area names/challenge records/tickets | PARTIAL |
| EV05 story events/waves/trials | story_*_repairs + F_STORY_*/F_MISSION_*/F_CHALLENGE_* | PARTIAL |
| EV06 seasonal | season.py + season groups + login_calendar | SOURCE_CONFIRMED mechanism |
| EV07 anniversary/login/limited | login_calendar.json, catchup_bonus.json, banner campaigns | DATA_SUPPORTED |
| EV08 Event Center | **Không có** — Vortex là flat browser | REDESIGN needed |
| EV09 complete collab inventory | collab packs + event sources | PARTIAL completeness |
| EV10 custom namespace | Không áp dụng (Elvlin không có custom content) | N/A — owner-only |

## 4. Khác biệt thiết kế cốt lõi

| Exvius Offline (Vortex) | FFBE Remastered (owner) |
|---|---|
| Flat archive browser, permanent access | Event Center: historical browsing + manual unlock + replay |
| Season = UI grouping | Seasons = content curation, không phải availability gate |
| Solo-raid authored pacing | Giữ nguyên hoặc owner-approved adaptation |
| Không custom content | EV10 custom units/events namespace bắt buộc |
| Regional: GL primary + JP restores | GL/JP regional identity riêng biệt (11 collision pairs) |

→ Khuyến nghị: **REDESIGN** event layer; chỉ tái dùng data tables và
provenance labeling, không tái dùng Vortex làm design.

## 5. Unresolved

- Event stage/boss/reward linkage completeness: event_battles/
  event_encounters là generated artifacts — coverage vs shipped
  F_MAP_EVENT_MST chưa định lượng.
- Historical dates: một số banner có release dates (gacha_raid.json
  'release': '2017-03-17'); event-level dates chưa audit toàn bộ.
- Rerun semantics vs original limited windows: authored choice.
