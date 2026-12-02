# Báo cáo kiểm toán cuối cùng — FFBE Remastered

**Ngày:** 2026-12-02  
**Nhánh hiện tại:** `phase-6-event-center-collaboration`  
**Nhánh không đẩy:** `phase-6.1-event-progression-integrity`, `phase-6.2-event-center-visual-redesign`  
**Thay đổi chưa commit:** `tests/test_audit_tools.py`  
**Công cụ Godot:** 4.7.2-stable (arch_linux)  
**Cổng quyền (rights gate):** `not_passed` trên tất cả giai đoạn  
**Nội dung runtime:** toàn bộ `SYNTHETIC_FIXTURE` / `REMASTERED_DESIGN`; không có dữ liệu gốc FFBE được nhập khẩu

---

## 1. Tổng quan dự án

FFBE Remastered là dự án Godot 4.7.2 độc lập, triển khai offline, mục tiêu là phiên bản PC bản الأصلي Windows và Linux (x86_64), giao diện landscape native. Dự án khôi phục lại nội dung Global (GL) và Nhật Bản (JP) có thể lấy được từ các phiên bản sớm nhất cho đến cuối时代 (final era) của từng vùng. Không có quyền phân phối nội dung gốc FFBE; tất cả nội dung runtime là do dự án viết lại, gắn nhãn giả (synthetic fixture) hoặc thiết kế lại (remastered design).

---

## 2. Tiến độ các giai đoạn đã hoàn thành

| Prompt | Tên | Nhánh | Trạng thái | Báo cáo QA |
|--------|-----|-------|-----------|------------|
| P01 | Kiểm tra dữ liệu và tài nguyên toàn diện | `phase-0-source-audit` | Hoàn thành | `docs/audit/audit-report.md` |
| P02 | Godot Foundation và Character Viewer | `phase-1-godot-foundation` | Hoàn thành (14/15 tiêu chí) | `docs/qa/phase1-final-report.md` |
| P03 | Battle Engine (vertical slice chiến đấu) | `phase-2-battle-engine` | Hoàn thành | `docs/qa/phase2-final-report.md` |
| P04 | Nâng cấp nhân vật, trang bị, NV/NV+, TMR/STMR | `phase-3-character-progression` | Hoàn thành | `docs/qa/phase3-final-report.md` |
| P04.6 | Cứng chốt nền tảng P03 (importer, địa phương hóa, UI) | `phase-3-hardening` | Hoàn thành | `docs/qa/phase3-hardening-report.md` |
| P05 | Esper, Summon, nền tảng kinh tế mô phỏng | `phase-4-esper-summon-economy` | Hoàn thành | `docs/qa/prompt05-final-report.md` |
| P06 | Thế giới, khám phá, câu chuyện, nhiệm vụ | `phase-5-world-exploration-story` | Hoàn thành | `docs/qa/prompt06-final-report.md` |
| P06.1 | Cứng chốt tính toàn vẹn lưu và settlement thế giới | `phase-5-world-exploration-story` | Hoàn thành | `docs/qa/prompt06-final-report.md` |
| P06.1.1 | Guard chống khởi động lại trận khi settlement đang chờ | `phase-5-world-exploration-story` | Hoàn thành | `docs/qa/prompt06-final-report.md` |
| P07 | Event Center (nền tảng sự kiện ngoại tuyến) | `phase-6-event-center-collaboration` | Hoàn thành | `docs/qa/prompt07-final-report.md` |

### Các điểm mốc Git đã tạo tag

| Tag | Commit đến | Giai đoạn |
|-----|------------|-----------|
| `checkpoint/prompt-01-source-audit` | `ffd3e640e362cc4423039b17274f7cf983481fa9` | P01 |
| `checkpoint/prompt-02-godot-foundation` | `d025bad3e736f090e60defb4341e3c2d92123f26` | P02 |
| `checkpoint/prompt-03-battle-engine` | `bd9bb68a20900a67603710e3cd8d8d342886cb37` | P03 |
| `checkpoint/prompt-04-character-progression` | `eeb1f5881f3a3da5698e8492ced7bb11137381da` | P04 |
| `checkpoint/prompt-05-esper-summon-economy` | `34d7b35bf85fa3cf9c8b1a25149cedc7a8091629` | P05 |
| `checkpoint/prompt-06-world-exploration-story` | `af9cceaca88cf7de92dcb96907c40223f0783fa2` | P06 |
| `checkpoint/prompt-06.1-world-integrity` | `d3d5fd8805cadae82cc4389e676c776f9ed1f9c4` | P06.1 |
| `checkpoint/prompt-06.1-direct-restart-guard` | `13c370f8cd064c84f2e9363016dac7f28c092579` | P06.1.1 |
| `checkpoint/prompt-07-event-center` | `a147ba93cf866101b56092631516595ac9d4ecdb` | P07 |

### PR đang mở (draft, chưa hợp nhất)

| PR | Nhánh cơ sở (base) | Nhánh đầu (head) | Trạng thái |
|----|-------------------|------------------|-----------|
| #1 | `main` | `chore/agent-skills` | Mở |
| #2 | `main` | `docs/feature-master-list` | Mở |
| #3 | `phase-0-source-audit` | `phase-1-godot-foundation` | Mở, draft |
| #4 | `phase-1-godot-foundation` | `phase-2-battle-engine` | Mở, draft |
| #5 | `phase-2-battle-engine` | `phase-3-character-progression` | Mở, draft |
| #6 | `phase-3-character-progression` | `phase-3-hardening` | Mở, draft |
| #7 | `phase-3-hardening` | `phase-4-esper-summon-economy` | Mở, draft |
| #8 | `phase-3-hardening` | `phase-4-esper-summon-economy` | Mở, draft |
| #9 | `phase-4-esper-summon-economy` | `phase-5-world-exploration-story` | Mở, draft |
| #10 | `phase-5-world-exploration-story` | `phase-6-event-center-collaboration` | Mở, draft |

`main` giữ nguyên tại `6232acab9fa75fafd8a7c9a2099a1c94c08fa51e`, không được hợp nhất tự động.

---

## 3. Kết quả kiểm toán nguồn và tài nguyên (P0)

### 3.1 Nguồn được kiểm tra

| Nguồn | Kho chứa | Vùng | Bản sửa | Tập tin | Kích thước (byte) |
|-------|----------|------|---------|---------|-------------------|
| DaddyRaegen/ffbe_asset_dump | GitHub | GL + JP + shared | `f82d603c...` | 148,131 | 3,596,307,289 |
| DanUgore/ffbe_data | GitHub | GL + JP | `ce7d98a6...` | 37 | 77,884,391 |

### 3.2 Phân loại xác thực (tổng)

| Trạng thái | Số dòng mục录 |
|----------|---------------|
| RECOVERED | 35,896 |
| PARTIAL | 32 |
| UNAVAILABLE | 3 |
| UNVERIFIED | 0 |
| VERIFIED | 0 |

Không có mục nào được đánh dấu `VERIFIED` chỉ vì phân tích thành công. Yêu cầu bằng chứng độc lập.

### 3.3 Va chạm ID khu vực

Tổng ứng viên va chạm: **5,181**.

| Loại va chạm | Số lượng |
|-------------|----------|
| different_ids_same_name_candidate | 2,948 |
| same_native_id_different_regional_names | 2,217 |
| same_native_id_label_variant | 16 |

11 ID hình thức đơn vị có va chạm GL/JP được ghi nhận, giữ riêng biệt bằng định dạng hợp hợp `unit:GL:<id>` và `unit:JP:<id>`, không hợp nhất tự động.

### 3.4 Tham chiếu chưa giải quyết

Báo cáo P0 ghi nhận **651** tham chiếu chưa giải quyết. Sau phân loại (`docs/audit/unresolved-reference-classification.md`):

- Tất cả 651 là false positive do trình kiểm tra chỉ tra cứu tham chiếu công thức trong `item.json`, trong khi các bản ghi khai báo loại `EQUIP` hoặc `MATERIA`.
- Sau khi tra cứu theo loại đã khai báo: số chưa giải quyết là **0**.
- `missing-references.json` giữ nguyên như đầu ra P0; không chỉnh sửa dữ liệu nguồn.

### 3.5 Phủ dụng tài nguyên

Tập tin đã kiểm kho: **148,168**; byte: **3,674,191,680**. Chỉ 161 tập tin có SHA-256 (không tải blob nhị phân hàng loạt). Không có tập tin độ dài 0, không có định dạng không được hỗ trợ, không có tham chiếu tài nguyên danh mục bị thiếu (0/31,725 đã kiểm tra).

### 3.6 Hạn chế pháp lý

- Không kho chứa nào có tệp LICENSE; công khai không phải là giấy phép phân phối.
- Tên FFBE, nhân vật, tác phẩm nghệ thuật, văn bản và âm thanh có thể được bảo hộ bởi Square Enix hoặc các bên sở hữu quyền khác.
- Không sao chép tài nguyên gốc vào kho chứa trong giai đoạn này.
- Nội dung rút xuất từ CPK/DAT chỉ là nguồn gốc (provenance), không phải giấy phép.

---

## 4. Kiến trúc và mô hình nội dung

### 4.1 Định dạng hợp hợp (composite identity)

Tất cả nội dung sử dụng định dạng `kind:REGION:native_id@form`, ví dụ:
- `unit:GL:900001@base` khác `unit:JP:900001@base` (cùng ID bản địa, vùng khác nhau)
- `loc:GL:1101@haven`, `quest:GL:3100@oath`, `encounter:GL:950001@skirmish`
- `event:GL:980001@stargarden`, `stage:GL:980101@gate`

Không bao giờ dùng ID số bản địa làm khóa chính đơn lẻ. GL và JP giữ riêng biệt, không có sự tương đương ngụ ý.

### 4.2 Các lớp hệ thống

| Lớp | Tập tin chính | Trách nhiệm |
|-----|--------------|-------------|
| Orchestrator | `game/battle/battle_manager.gd` | Điều phối trận, phát sự kiện |
| Đánh thức | `game/battle/damage_calculator.gd` | Công thức vật lý/magia, phương sai kết quả |
| Chuỗi liên kết | `game/battle/chain_manager.gd` | Đăng ký chuỗi dựa trên khung logic, giới hạn 300% |
| Giới hạn lực | `game/battle/limit_burst_manager.gd` | Đo l량 LB, giới hạn tự động 12 cryst/lượt |
| AI đối thủ | `game/battle/enemy_ai.gd` | Quyết định đối thủ dữ liệu, xác định |
| Trạng thái đối chiến | `game/battle/combatant_state.gd` | Thiết bị carrier trạng thái chiến đấu |
| Hệ thống lưu | `game/core/save_manager.gd` | Lưu thâm atomic, bản sao lưu, định dạng phiên bản |
| Trạng thái người chơi | `game/core/player_state.gd` | Trạng thái người chơi có thể ghi, định dạng v4 |
| Kho chứa nội dung | `game/core/content_repository.gd` | Điểm vào nội dung chuẩn hóa, cổng giả |
| Hệ thống tiến trình | `game/progression/progression_system.gd` | EXP/cấp, stat pots, thức thức, NV, TMR/STMR |
| Hệ thống tồn kho | `game/progression/inventory_system.gd` | Hạn mức vị trí, trang bị/ngắt trang bị, visión thẻ |
| Giải quyết phần thưởng | `game/battle/reward_resolver.gd` | Khóa phần thưởng phân theo kiểu, idempotent |
| Hệ thống thế giới | `game/world/exploration_area.gd` | Di chuyển, va chạm, tương tác, đối thoại, nhiệm vụ |
| Hệ thống sự kiện | `game/systems/event_system.gd` (P07) | Lịch trình sự kiện, kho chứa trạng thái sự kiện |
| Hệ thống Esper | `game/systems/esper_system.gd` | Định nghĩa Esper, sở hữu, kích hoạt, SP |
| Hệ thống triệu hồi | `game/systems/summon_system.gd` | Trích ngẫu nhiên gắn hạt, khóa biên |
| Hệ thống kinh tế | `game/core/economy_system.gd` | Cửa sổ offline, hạn mức, khóa yêu cầu |
| Hệ thống cửa hàng | `game/core/shop_system.gd` | Mua hàng, giới hạn kho, khóa yêu cầu |
| Hệ thống chế tạo | `game/core/crafting_system.gd` | Công việc chế tạo, thời gian, khóa yêu cầu |

### 4.3 Định dạng lưu

- `user://player_state_v3.json`: định dạng tổng thể phiên bản 4, phần `world` phiên bản 1 (P06), phần `events` thêm (P07).
- `user://battle_progress.json`: định dạng phiên bản 2.
- `user://settings.json`: cài đặt người chơi.
- Lưu thâm (atomic write), bản sao lưu trước khi ghi, khôi phục bản sao lưu nếu đổi tên cuối cùng thất bại.
- Trạng thái tải: `NORMAL`, `MIGRATING`, `READ_ONLY_FUTURE_VERSION`, `LOAD_FAILED`.
- Giao dịch: `transaction()` snapshot toàn bộ, kiểm tra trước khi commit, một lần ghi `atomic_write()`, phát một tín hiệu `state_changed`; writes nested bị từ chối.

### 4.4 Địa phương hóa

| Ngôn ngữ | Trạng thái | Số khóa (P07) |
|----------|-----------|---------------|
| `vi` | Mặc định | 917 (khối hợp nhất) |
| `en` | Phải để lại | 917 |
| `ja` | Hỗ trợ | 917 |

- Không có khóa bị thiếu, không có sự không khớp dấu giữ chỗ.
- Bản dinh điệu Tiếng Việt: 471/495 (P04.6) / cao hơn ở P07.
- Bản dinh điệu Tiếng Nhật: 100%.
- `LocaleManager` hỗ trợ chuyển đổi trực tiếp, lưu trù trên `PlayerState`.
- `FFBE_QA_LOCALE` chỉ là ghi đè bắt đầu chụp QA, không ghi cài đặt.

---

## 5. Kết quả kiểm thử tự động

| Kiểm tra | Lệnh | Kết quả cuối cùng |
|----------|------|-------------------|
| Godot import | `godot --headless --path game --import` | exit 0, không có lỗi script/phân tích |
| Godot toàn bộ | `godot --headless --path game --script res://tests/test_runner.gd` | `4058 passed, 0 failed`, exit 0 (P07) |
| Godot tiêu cực | `FFBE_TEST_NEGATIVE_CONTROL=1 ...` | `4058 passed, 1 failed`, exit 1 |
| Python | `python3 -m unittest discover -s tests -v` | `116 tests OK`, exit 0 (P07) |
| Bảo mật nhập khẩu | `python3 -m unittest tests.test_phase3_importer -v` | `22 tests OK`, exit 0 |
| Dữ liệu thế giới + công cụ QA | `python3 -m unittest tests.test_prompt06_world_data tests.test_phase3_qa_tools -v` | `41 tests OK`, exit 0 |
| Địa phương hóa | `python3 tools/localization/coverage_report.py` | `status: pass`, 917 khóa, 0 thiếu |
| Báo cáo trực quan | `python3 tools/qa/prompt07_visual_report.py` | 180 cặp PNG/tiếp begle, 0 dòng lỗi runtime |

### Xuất bản (P07)

| Đối tượng | Trạng thái |
|-----------|------------|
| Linux export release | exit 0, ELF64 x86-64 |
| Windows export release | exit 0, PE32+ x86-64 |
| Linux smoke (headless) | exit 0, 0 dòng lỗi |
| Windows runtime | KHÔNG CHẠY (không có máy chủ Windows) |

---

## 6. Các chặn trở ngại và rủi ro còn lại

| Vấn đề | Mức độ | Chi tiết |
|--------|--------|----------|
| Mẫu xuất Godot 4.7.2.stable | Cao | Thiếu `linux_debug.x86_64`, `linux_release.x86_64`, `windows_debug_x86_64.exe`, `windows_release_x86_64.exe`. PCK được tạo nhưng không có bản thực thi bản địa. |
| Chạy thử Windows | Trung bình | Không có máy chủ Windows trên máy chủ Linux; xuất thành công không phải bằng chứng chạy thử. |
| Cổng quyền | Cao | `not_passed` trên tất cả giai đoạn; không có nội dung gốc FFBE/Elvlin được nhập khẩu. Không thể phân phối công khai. |
| Phê duyệt trực quan | Trung bình | Không có kiểm tra hình ảnh chủ観; chụp ảnh thực chỉ xác nhận hình học và không có dòng lỗi runtime. |
| P08+ | Chưa bắt đầu | Chờ chủ sở hữu phê duyệt điểm mốc P07 trước khi bắt đầu giai đoạn tiếp theo. |
| Lưu tương lai/lỗi đọc không được | Trung bình | Giữ khóa để chủ sở hữu khôi phục; không tự động ghi đè dữ liệu đó. |
| Khôi phục pending chỉ trong bộ nhớ | Trung bình | Nếu quá trình kết thúc bất thường trước khi Retry Save, kết quả bầm dặn pending không được khôi phục. |

---

## 7. Kết luận

Tất cả giai đoạn từ P01 đến P07 đã được triển khai và xác thực với nội dung dự án viết lại, không có tài nguyên gốc FFBE. Hệ thống chiến đấu, tiến trình nhân vật, thế giới khám phá, kinh tế mô phỏng, Esper, triệu hồi và Event Center đều hoạt động xác định và được kiểm thử tự động. Các chặn trở ngại chính là yếu tố bên ngoài (mẫu xuất Godot, cổng quyền, máy chủ Windows cho chạy thử) chứ không phải lỗi mã nguồn.

Báo cáo này được trình bày để phê duyệt trước khi chuyển sang P08 (Endgame và thử thách).
