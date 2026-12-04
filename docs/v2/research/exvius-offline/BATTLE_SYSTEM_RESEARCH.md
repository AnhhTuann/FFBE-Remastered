# V2.03 — Battle System Research

**Reference:** exvius-offline @ `34d9971`
**Evidence:** BAT-01…04

## 1. Phân chia trách nhiệm (SOURCE_CONFIRMED)

**Combat chạy trong original client** (Cocos2d-x `libgame.so`) — engine
Python KHÔNG reimplement battle simulation. Server chỉ cung cấp:

1. **Battle content resolution** (`battle_content.py`):
   - `F_MISSION_PHASE_MST` (`Wg1a5VJR`): phase → battle phase chứa
     **lottery id**.
   - `F_BATTLE_LOTTERY_MST` (`9VK5gHyN`): lottery → battle group + weight.
   - `F_BATTLE_GROUP_MST` (`Z23dpayU`): group → enemy slots
     (part id, order, position, flags).
   - `F_MONSTER_MST` (`BrjD06sM`) → dictionary MonsterId + name.
   - `F_MONSTER_PARTS_MST` (`4F1Zpy7V`): battle stats, DamageFrame, AiID,
     drop list.
   - `F_MONSTER_SKILL_MST` (`wJE09yxD`): in-battle action definitions.
   - Nguồn: JP EoS/Memorial client-side MST tables decode bởi
     `harness/fetch_jp_battle_oracle.py` → `jp_battle_oracle/decoded/*.ndjson`
     — **first-party SE data** qua community CDN.

2. **GL-specific workaround (SOURCE_CONFIRMED):** GL client **không có**
   `BattleLotteryMstList` trong `libgame.so` → server resolve pool→group
   và gửi *resolved group id* trong phase's `2fY1IomW`. JP resolve
   client-side nên JP ships lottery. → Đây là khác biệt kiến trúc GL vs JP
   quan trọng cho remaster: enemy-group selection là server-side ở GL.

3. **Break/status content (SOURCE_CONFIRMED):** `content/battle/
   break_status.json` — part có `MonsterBreakID` (`e56NZY42`) ≠ 0 cần
   rows `BJ6A0KTt` + `7KCkJd1E`; hai bảng này *transmitted, never shipped*
   → recovered definitions từ datamine/guides; **missing defs bị reject
   thay vì xóa mechanic**.

4. **Battle rewards/settlement:** `exvius_rewards.py` decode native
   rated reward tuples (`kind:id:count:rate...` formats 3/4/5/7/9/10
   fields); `exvius_repeat.py` attempt ledger; challenge rows từ
   `F_CHALLENGE_MST.ndjson` (trừ Clash mode).

## 2. Coverage theo mechanic (cho V2.04)

| Cơ chế | Trong Exvius Offline | Evidence |
|---|---|---|
| Party composition, unit stats | Client-side; stats derive từ F_UNIT_MST | PROG-02 |
| Turn order, AI | Client-side (AiID → F_MONSTER_SKILL_MST actions) | BAT-01 |
| Phys/mag/hybrid/fixed damage, elements, resists, imperils, breaks, buffs/debuffs, status, chaining, multi-hit, multicast | **Original client logic** — server không reimplement | BAT-04 HYPOTHESIS |
| Limit Burst, Brave Shift, Leader Skills | Client-side; LB art fetch hook ở JP track | BAT-04, ASSET-03 |
| Field effects, Morale | Client-side; morale-battle ability texts trong data | BAT-04 |
| Espers | F_*_MST data; combat client-side | UNVERIFIED depth |
| Victory/defeat, rewards | Client báo; server ghi + rewards decode | BAT-01, SVC-02 |

## 3. Kết luận

- Exvius Offline **không cung cấp** reimplementation nào của damage
  formulas — nó *tận dụng* original client. Mọi con số mechanics trong
  docs này là **HYPOTHESIS** cho tới khi V2.04 validate với data gốc.
- Giá trị cho remaster: (a) bảng chain lottery→group→parts→skills là
  **first-party decoded** — nguồn tốt cho enemy/battle content;
  (b) break_status.json cho biết chính xác bảng nào *không* ship và
  cần community recovery; (c) reward tuple grammar đã decode.
- Cảnh báo: community break defs và "reconstructed combat sources"
  (`audit_reconstructed_combat_sources.py`, `repair_omitted_global_combat.py`)
  cho thấy một phần battle content là **reconstruction**, không phải
  recovered nguyên bản.
