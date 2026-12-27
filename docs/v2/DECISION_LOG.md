# Nhật ký quyết định — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-03  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Quyết định V2.00

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.00.01 | Khôi phục V1 dưới dạng tag `archive/v1-prototype` tại HEAD `f9f4ed5` | 2026-12-02 | Tác nhân Kilo | Bản sao an toàn của V1 Technical Prototype / Pre-Alpha |
| D2.00.02 | Tạo nhánh phát triển `rebuild/v2` từ HEAD V1 | 2026-12-02 | Tác nhân Kilo | Giữ tất cả thay đổi chưa commit trong working tree |
| D2.00.03 | Chơi game V1 được coi là Technical Prototype / Pre-Alpha, không phải game gần hoàn thành | 2026-12-02 | Chủ sở hữu | Số liệu kiểm thử tự động V1 không phải bằng chứng độ trung thực nội dung gốc |
| D2.00.04 | Áp dụng chiến lược Data-first Restoration cho V2 | 2026-12-02 | Chủ sở hữu | Thu thập dữ liệu gốc trước khi xây dựng hệ thống mới |
| D2.00.05 | Giữ nguyên yêu cầu Event và Gacha của chủ sở hữu (SM01–SM04, EV01–EV10) | 2026-12-02 | Chủ sở hữu | Không thay thế bằng thiết kế Exvius Offline |
| D2.00.06 | Exvius Offline là tham khảo, không phải kiến trúc mục tiêu | 2026-12-02 | Tác nhân Kilo | FFBE Remastered là game Godot PC độc lập |
| D2.00.07 | Quyền gate đánh dấu `not_passed`; không nhập nội dung gốc FFBE/Elvlin vào runtime trong V2.00 | 2026-12-02 | Tác nhân Kilo | Không có giấy phép phân phối rõ ràng cho bất kỳ nguồn nào |
| D2.00.08 | Tự động commit và push sau mỗi batch trong phạm vi V2 được chủ sở hữu cho phép | 2026-12-02 | Chủ sở hữu | Ghi vào AGENTS.md |
| D2.00.09 | Không force push, không tự động hợp nhất vào `main` | 2026-12-02 | Tác nhân Kilo | Quy tắc an toàn Git |

---

## 2. Quyết định được đề xuất (chưa xác nhận)

| # | Quyết định được đề xuất | Ngày | Trạng thái | Ghi chú |
|---|-----------------------|------|-----------|---------|
| P2.00.01 | Sử dụng Godot 4.7.2-stable làm trình chơi game V2 | 2026-12-02 | Chờ xem xét | Bản dùng trong V1 |
| P2.00.02 | Lưu bản sao nguồn gốc bên ngoài Git công khai | 2026-12-02 | Chờ xem xét | Tránh commit tài nguyên lớn/bị giới hạn |
| P2.00.03 | Sử dụng định danh `kind:REGION:native_id@form` cho mọi nội dung | 2026-12-02 | Chờ xem xét | Bản dùng trong V1 |

---

## 3. Quyết định V2.01A

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01A.01 | Xây dựng công cụ thu hoạch nguồn dưới `tools/acquisition/` | 2026-12-02 | Tác nhân Kilo | Manifest, registry, journal, duplicate, downloader, extractor, plan |
| D2.01A.02 | Cấu trúc lưu trữ `content-local/{sources,archives,raw,extracted,normalized,assets,staging,reports}` | 2026-12-02 | Tác nhân Kilo | Gitignored, ngoài Git công khai |
| D2.01A.03 | Elvlin revision 39 là nguồn đệ nhất (primary), manifest đã lưu tại `content-local/sources/elvlin/39/latest.json` | 2026-12-02 | Tác nhân Kilo | 32 packs, ~21.57 GB, vừa đủ ổ đĩa 90 GB |
| D2.01A.04 | lyrgard/ffbeEquip repository tồn tại (master branch `5d1e23a2`) — không phải nguồn dữ liệu thô | 2026-12-02 | Tác nhân Kilo | URL chính xác: https://github.com/lyrgard/ffbeEquip |
| D2.01A.05 | Quyền gate `not_passed` vẫn giữ — KHÔNG bulk download, KHÔNG nhập runtime | 2026-12-02 | Tác nhân Kilo | Chờ chủ sở hữu cấp entry phê duyệt |

---

## 3. Quyết định V2.01A.1 (hardening pipeline)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|

---

## 4. Quyết định V2.12C (Status & Effect Engine)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.12C.01 | Triển khai EffectRegistry để load và index effect semantics từ `tools/combat/effect_registry.json` | 2026-12-14 | Tác nhân Devin | Cung cấp lookup, classification, và evidence tracking cho tất cả effect opcodes |
| D2.12C.02 | Tạo EffectInstance để đại diện cho một effect instance đang active trên unit với lifecycle management | 2026-12-14 | Tác nhân Devin | Bao gồm application time, duration, stacking rules, dispel eligibility, status resistance |
| D2.12C.03 | Xây dựng EffectLifecycle để quản lý lifecycle của tất cả active effects: application, ticking, expiration, dispel | 2026-12-14 | Tác nhân Devin | Tất cả operations tạo ra traceable events cho battle logs |
| D2.12C.04 | Implement StatusResolver để xử lý status ailments: poison, blind, sleep, paralysis, confusion, petrification, stop, doom | 2026-12-14 | Tác nhân Devin | Tất cả parameters là COMMUNITY_DERIVED (provisional) |
| D2.12C.05 | Tạo ModifierResolver để xử lý stat modifiers, elemental modifiers, barriers, damage mitigation, killer modifiers | 2026-12-14 | Tác nhân Devin | Tích hợp với existing buff system |
| D2.12C.06 | Mở rộng EffectDispatcher với new effect categories: status, advanced, gauge | 2026-12-14 | Tác nhân Devin | Hỗ trợ status ailments, barriers, regeneration, dispel, gauge effects |
| D2.12C.07 | Thêm 20+ new event types cho effect system vào battle_state.gd | 2026-12-14 | Tác nhân Devin | Bao gồm effect_applied, status_applied, modifier_applied, barrier_absorb, etc. |
| D2.12C.08 | Tích hợp effect system vào battle_engine.gd: initialize sau setup, tick effects mỗi turn, check can_act cho status-blocked units | 2026-12-14 | Tác nhân Devin | Effect system processed automatically trong run() loop |
| D2.12C.09 | Implement stacking rules: replace (default), additive, strongest, independent | 2026-12-14 | Tác nhân Devin | Per-effect stacking rules UNVERIFIED, dùng default replace |
| D2.12C.10 | Status resistance calculated từ SPR stat + status_resist buffs + effect-based resistance, capped at 100% | 2026-12-14 | Tác nhân Devin | PROVISIONAL formula, chưa source-verified |
| D2.12C.11 | Doom effect implemented với turn-based countdown, kill unit khi remaining_turns <= 0 | 2026-12-14 | Tác nhân Devin | COMMUNITY_DERIVED parameters |
| D2.12C.12 | Barrier absorption implemented với damage type support (all/physical/magical) | 2026-12-14 | Tác nhân Devin | PROVISIONAL barrier types, absorption mechanics clear |
| D2.12C.13 | Regeneration effects implemented cho HP và MP với tick-based healing | 2026-12-14 | Tác nhân Devin | COMMUNITY_DERIVED parameters |
| D2.12C.14 | Dispel effects implemented với type-based removal (all/buff/debuff/status) | 2026-12-14 | Tác nhân Devin | Dispel precedence UNVERIFIED |
| D2.12C.15 | Gauge effects implemented cho LB gauge fill, leader skill gauge placeholder | 2026-12-14 | Tác nhân Devin | LB gauge only, LS gauge future implementation |
| D2.12C.16 | Tất cả effect operations sử dụng seeded RNG cho determinism | 2026-12-14 | Tác nhân Devin | Same seed + scenario + ruleset ⇒ identical fingerprint |
| D2.12C.17 | Unsupported opcodes rejected explicitly, không silent no-op | 2026-12-14 | Tác nhân Devin | Unknown/unsupported effects reject whole ability |
| D2.12C.18 | Không implement Brave Shift, Limit Burst activation, leader skills, passives, enemy AI trees | 2026-12-14 | Tác nhân Devin | Cần separate milestones |
| D2.12C.19 | Param positions vẫn unverified upstream (param_names=null) | 2026-12-14 | Tác nhân Devin | Tất cả param extraction heuristics là PROVISIONAL |
| D2.12C.20 | Status ailment parameters đều là COMMUNITY_DERIVED | 2026-12-14 | Tác nhân Devin | Không claim verified original behavior |
| D2.01A1.01 | Downloader: xử lý HTTP 200 khi gửi Range, validate Content-Range, verify kích thước + SHA-256 trước khi xuất bản, hồi phục từ partial hỏng, kiểm tra dung lượng ổ đĩa, retry có giới hạn + backoff, giới hạn kích thước tải, không ghi đè snapshot đã xác minh | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/downloader.py` |
| D2.01A1.02 | Extractor: validate toàn bộ thành viên trước khi ghi, chặn traversal/symlink/trùng path/entries xung đột, giới hạn kích thước đã giải nén + dung lượng ổ đĩa, phát hiện ZIP hỏng, giải nén vào temp staging, xuất bản nguyên tử, dọn dẹp khi thất bại | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/extractor.py` |
| D2.01A1.03 | Manifest: validate schema, revision, ID an toàn, provider ID, URL HTTPS, hash và kích thước; chặn manifest không hợp lệ/trống | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/manifest.py` |
| D2.01A1.04 | Planning: tính toán yêu cầu lưu trữ (archives + extraction + temp + safety reserve), tính đến tệp đã xác minh và partial download | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/plan.py` |
| D2.01A1.05 | Authorization: kiểm tra fail-closed trước khi tải, tách biệt local_acquisition / runtime_usage / redistribution, không coi phê duyệt chủ sở hữu là quyền dritte bên, không bịa bản ghi quyền | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/authorization.py` |
| D2.01A1.06 | CLI: `plan`, `status`, `download`, `verify`, `extract`; dry-run không tải; verify tệp thực không tin journal mù quáng | 2026-12-02 | Tác nhân Kilo | `tools/acquisition/cli.py` |
| D2.01A1.07 | Tests: 58/58 (unit + integration với HTTP server cục bộ), không phụ thuộc manifest gitignored, chạy được trên clone mới | 2026-12-02 | Tác nhân Kilo | `tests/acquisition/` |

---

## 4. Quyết định V2.01B (Full Elvlin Data Acquisition)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01B.01 | Phê duyệt local_acquisition cho elvlin/39, từ chối runtime_usage và redistribution | 2026-12-02 | Chủ sở hữu (V2.01B) | `data/import-approvals/registry.json`; evidence trỏ đến GitHub công khai |
| D2.01B.02 | Tải xuống 32/32 packs từ manifest Elvlin rev 39, xác minh SHA-256 và kích thước | 2026-12-02 | Tác nhân Kilo | `content-local/archives/elvlin/39/`; 21,566,251,786 bytes |
| D2.01B.03 | Trích xuất 32/32 packs vào `content-local/extracted/elvlin/39/` | 2026-12-02 | Tác nhân Kilo | 22,938,999,848 bytes, 18,090 tệp, 14,539 duy nhất, 3,551 trùng |
| D2.01B.04 | Không tải APK Exvius Offline (41.6 MB) — không phải phần của batch này | 2026-12-02 | Tác nhân Kilo | Giới hạn trong V2.01B |
| D2.01B.05 | Dữ liệu nằm ngoài Git (gitignored), không commit tài nguyên gốc | 2026-12-02 | Tác nhân Kilo | Bảo toàn quy tắc `.gitignore` V2.01A |
| D2.01B.06 | Sao lưu dự án sở hữu + siêu dữ liệu an toàn vào kho từ xa riêng `AnhhTuann/FFBE-Remastered-Data` (PRIVATE). Kho chứa Elvlin và nội dung bị hạn chế KHÔNG được sao lưu từ xa (quyền gate `not_passed`). | 2026-12-02 | Tác nhân Kilo | `tools/backup/` (scanner, uploader, restorer, CLI, journal); 1,172 tệp, ~798 KB, tất cả đã xác minh |
| D2.01B.07 | Sửa lỗi scanner: `.gitignore` bị phân loại nhầm thành "git internals" do `startswith(".git")` khớp tên tệp bắt đầu bằng `.git`; đổi thành `startswith(".git/")` chỉ khớp thư mục `.git/`. | 2026-12-02 | Tác nhân Kilo | `tools/backup/scanner.py:76` |
| D2.01B.08 | Sửa lỗi uploader: `git add` không kèm `-f` gây lỗi với tệp bị gitignore; `git show` dùng chế độ text làm hỏng nội dung nhị phân; `upload_eligible` bỏ qua tệp đã tải lên mà không so sánh SHA-256 (không phát hiện tệp đã thay đổi). | 2026-12-02 | Tác nhân Kilo | `tools/backup/uploader.py` |
| D2.01B.09 | Sửa lỗi restorer: `git show` dùng chế độ text và `content.encode("utf-8")` làm hỏng tệp nhị phân khi khôi phục; đổi sang chế độ raw bytes. | 2026-12-02 | Tác nhân Kilo | `tools/backup/restore.py` |

---

## 4. Quyết định V2.01B.2 (Disaster Recovery Hardening)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01B2.01 | Lưu trữ manifest chụp ảnh đã thanh toán (sanitized) và chỉ số khôi phục trong kho từ xa riêng. Ghi commit từ xa chính xác cho mỗi chụp ảnh. Cho phép khám phá chụp ảnh mà không cần nhật ký hoặc thư mục chụp ảnh cục bộ. | 2026-12-02 | Tác nhân Kilo | `tools/backup/snapshot.py` (to_sanitized_dict), `tools/backup/uploader.py` (upload_snapshot_manifest, upload_recovery_index) |
| D2.01B2.02 | Xác thực thực tế từ xa: lấy kho lưu trữ từ xa trước khi xác minh, xác minh commit từ xa chính xác và nội dung tệp, không coi Git HEAD cục bộ là xác minh từ xa, xác minh danh tính kho lưu trữ trước khi tải lên, không bao giờ force push. | 2026-12-02 | Tác nhân Kilo | `tools/backup/uploader.py` (verify_repo_identity, fetch_remote, get_remote_head_commit, verify_upload) |
| D2.01B2.03 | Khôi phục an toàn: khôi phục từ commit từ xa đã chọn, xác thực đường đi (chặn path traversal và symlink), xác thực kích thước và SHA-256 tệp tạm trước khi xuất bản, bảo toàn tệp hiện có nếu khôi phục thất bại, hỗ trợ khôi phục vào thư mục hoàn toàn trống, báo cáo riêng tệp bị thiếu và bị hạn chế. | 2026-12-02 | Tác nhân Kilo | `tools/backup/restore.py` (_validate_relative_path, restore_file, get_missing_and_restricted) |
| D2.01B2.04 | Bảo mật sao lưu: không phân loại tệp là thuộc sở hữu dự án chỉ vì nằm trong tools/, tests/ hoặc docs/. Loại bỏ thông tin xác thực, tệp môi trường, mã thông báo, bộ nhớ cache, tệp tạm và nội dung thứ ba không được phê duyệt. Bỏ qua `.backup-work/` và tệp tạm sao lưu. Không tải lên kho lưu trữ gốc FFBE hoặc tài sản bị hạn chế mà không có giấy phép có đăng ký. Không bịa giấy phép. Bảo toàn tất cả dữ liệu cục bộ. | 2026-12-02 | Tác nhân Kilo | `tools/backup/scanner.py` (_is_excluded, EXCLUDED_NAME_PATTERNS, EXCLUDED_DIR_PREFIXES), `.gitignore` (`.backup-work/`) |
| D2.01B2.05 | Kiểm thử hồi phục trên máy mới: thực hiện kiểm thử khôi phục dữ liệu khủng hoảng với kho GitHub riêng. Không có thư mục làm việc sao lưu, không có nhật ký cục bộ, không có siêu dữ liệu chụp ảnh. Lấy chụp ảnh đã xác minh từ xa và khôi phục tất cả tệp đủ điều kiện. Xác minh mọi tệp đã khôi phục bằng SHA-256. Kiểm thử tệp văn bản, nhị phân, lựa chọn phiên bản chụp ảnh, hoạt động bị gián đoạn và nội dung hỏng. | 2026-12-02 | Tác nhân Kilo | `tests/backup/test_backup.py` (FreshMachineRecoveryTests), kiểm thử thực tế: 1,131/1,131 tệp xác minh OK |
| D2.01B2.06 | Hỗ trợ sao lưu ổ cứng ngoài: luồng làm việc có thể cấu hình cho ổ cứng ngoài. Ưu tiên lưu trữ bộ lưu trữ gốc đã xác minh thay vì sao lưu cả bộ lưu trữ và đã trích xuất. Kiểm tra giấy phép, dung lượng có sẵn và SHA-256. Không bao giờ xóa dữ liệu nguồn sau khi sao lưu. Chỉ khai báo sao lưu tồn tại khi đích thực tế đã được cung cấp và xác minh. | 2026-12-02 | Tác nhân Kilo | Tài liệu trong PROGRESS_TRACKER.md |
| D2.01B2.07 | Luồng làm việc tự động: AGENTS.md yêu cầu lập kế hoạch sao lưu, sao lưu tiến bộ đủ điều kiện và xác thực từ xa sau mỗi batch. Tránh băm toàn bộ bộ dữ liệu 44 GB không thay đổi trên mỗi prompt. Cập nhật AGENTS.md, PROGRESS_TRACKER.md (V2.01 đang tiến hành), DECISION_LOG.md và tài liệu khôi phục dữ liệu khủng hoảng. Bảo toàn yêu cầu Event và Gacha của chủ sở hữu. | 2026-12-02 | Tác nhân Kilo | `AGENTS.md`, `docs/v2/PROGRESS_TRACKER.md`, `docs/v2/DECISION_LOG.md` |

---

## 5. Quyết định V2.01C (Global/Japan Structured Data Acquisition)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01C.01 | Phê duyệt local_acquisition cho aenigmatic-gl/9572737, aenigmatic-jp/ea7d9fa, danugore/ce7d98a | 2026-12-03 | Chủ sở hữu (V2.01C) | `data/import-approvals/registry.json` cập nhật; evidence trỏ đến GitHub công khai |
| D2.01C.02 | Tạo manifest có schema 1 cho mỗi nguồn với SHA-256 và kích thước tệp | 2026-12-03 | Tác nhân Kilo | Manifest lưu tại `content-local/sources/<provider>/<revision>/latest.json` |
| D2.01C.03 | Tải xuống 32/32 file aEnigmatic GL (9572737), 133.86 MB, 100% xác minh SHA-256 | 2026-12-03 | Tác nhân Kilo | `content-local/archives/aenigmatic-gl/9572737/` |
| D2.01C.04 | Tải xuống 30/30 file aEnigmatic JP (ea7d9fa), 92.98 MB, 29/30 xác minh (1 duplicate: summons_stat_patterns) | 2026-12-03 | Tác nhân Kilo | `content-local/archives/aenigmatic-jp/ea7d9fa/`; duplicate detection hoạt động |
| D2.01C.05 | Tải xuống 32/32 file DanUgore (ce7d98a: 15 GL + 17 JP), 68.75 MB, 100% xác minh SHA-256 | 2026-12-03 | Tác nhân Kilo | `content-local/archives/danugore/ce7d98a/`; ID tiền tố `gl_`/`jp_` tránh xung đột |
| D2.01C.06 | Kiểm tra schema thực tế: aEnigmatic dùng dict với ID composite keys; DanUgore dùng dict tương tự; Elvlin dùng ndjson với field name hashed | 2026-12-03 | Tác nhân Kilo | Báo cáo: `content-local/reports/v201c-schema-inspection.json` |
| D2.01C.07 | So sánh chéo nguồn: overlap thấp giữa aEnigmatic GL (1751 units) và DanUgore GL (269 units) do khác thời gian (2018 vs mới); JP overlap cao hơn (394/1683 units) | 2026-12-03 | Tác nhân Kilo | KHÔNG gộp GL/JP chỉ vì ID trùng; bảo toàn provenance từng nguồn |
| D2.01C.08 | lyrgard/ffbeEquip là công cụ web (processed data), không phải nguồn dữ liệu thô; không acquire dưới V2.01C | 2026-12-03 | Tác nhân Kilo | Static data đã processed cho web app; ghi nhận trong SOURCE_ACQUISITION_PLAN |
| D2.01C.09 | Summons.json chứa 20/21 summon entries (không phải historical gacha banners); xác định mục đích thực tế | 2026-12-03 | Tác nhân Kilo | Gacha history cần evidence riêng |
| D2.01C.10 | Sao lưu V2.01C: snapshot `fa489e71`, remote commit `3756b0c8`, 1,131 files, 51.84 KB, verified OK | 2026-12-03 | Tác nhân Kilo | Chỉ project-owned + safe metadata; third-party data KHÔNG backup remote |
| D2.01C.11 | Tests: 66/66 acquisition tests passed, 30/30 backup tests passed | 2026-12-03 | Tác nhân Kilo | Full workflow idempotent verified |
| D2.01C.12 | Dung lượng ổ đĩa sau V2.01C: 44 GB free (trên 20 GiB minimum) | 2026-12-03 | Tác nhân Kilo | An toàn cho các batch tiếp theo |

---

## 6. Quyết định V2.01D (Visual Asset Acquisition — DaddyRaegen/ffbe_asset_dump)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01D.01 | Phê duyệt local_acquisition cho daddyraegen/f82d603, từ chối runtime_usage và redistribution | 2026-12-03 | Chủ sở hữu (V2.01D) | `data/import-approvals/registry.json` cập nhật; evidence trỏ đến GitHub công khai |
| D2.01D.02 | Clone DaddyRaegen/ffbe_asset_dump tại revision f82d603c90ec799f539280267d3af7589c79f117 thành công (~3.5 GB, 147k+ files) | 2026-12-03 | Tác nhân Kilo | `/tmp/ffbe_sources/daddyraegen/`; Git LFS không cần thiết |
| D2.01D.03 | Tạo manifest V2.01D với phân loại 28 thư mục tài sản chính, catalog files, reports, và 11 collision IDs | 2026-12-03 | Tác nhân Kilo | `content-local/sources/daddyraegen/manifest.json` (SHA-256: 60730f967b46557a92421643a9cfe75ef59dbe6851eece627cf41c5cb2ee16d3) |
| D2.01D.04 | Xác nhận 11 ID đụng độ (collision IDs) giữa GL và JP units trong catalog/unit_master.json | 2026-12-03 | Tác nhân Kilo | Master IDs: 401014207, 401014217, 401014307, 401014317, 401014507, 401014517, 401014607, 401014617; cần regional master entry để load đúng assets |
| D2.01D.05 | data.json chứa 1,916 base-unit entries (story, summon, event, friendPoints, unknown) với identity_status: shared, regional_only, regional_collision (8), unresolved_asset_only (21) | 2026-12-03 | Tác nhân Kilo | canonical_name, master_id, forms với explicit asset paths |
| D2.01D.06 | Tài sản lớn nhất: animated_gifs (1.5 GB, 37,968 files), battle_bg (902 MB), unit_animated (386 MB), monster_animated (133 MB) | 2026-12-03 | Tác nhân Kilo | Cần cân nhắc việc giữ animated_gifs (preview only) cho pipeline sau |
| D2.01D.07 | Một số thư mục asset (unit_animated_csv, unit_illustrations, unit_icons, vc_animated_csv, vc_vignette_icon, etc.) hiển thị 0 file trong du -sh nhưng có thể chứa tệp theo dõi Git; cần kiểm tra chi tiết trước khi sử dụng | 2026-12-03 | Tác nhân Kilo | Lưu ý trong manifest; kiểm tra lại khi cần |
| D2.01D.08 | Quyền gate vẫn `not_passed` cho runtime_usage/redistribution; DaddyRaegen data KHÔNG backup remote | 2026-12-03 | Tác nhân Kilo | Chỉ backup metadata (manifest, registry, progress, decisions) |
| D2.01D.09 | Cần copy clone từ /tmp/ffbe_sources/daddyraegen/ vào content-local/archives/daddyraegen/f82d603/ cho local backup trước khi chạy backup plan | 2026-12-03 | Tác nhân Kilo | Phần của quy trình backup V2.01D |
| D2.01D.10 | **Đính chính:** số liệu phân loại tài sản trong PROGRESS_TRACKER mục 7 được tạo từ `du -sh` và không phải số tệp thực tế; thay bằng số liệu xác minh Git tree tại V2.01E | 2026-12-03 | Tác nhân Devin | Mục 8 PROGRESS_TRACKER |

---

## 7. Quyết định V2.01E (Asset Integrity, Coverage, Backup Hardening)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01E.01 | Xác minh toàn bộ persistent DaddyRaegen copy bằng `git ls-tree -r` blob SHA-1 (không cần object store): 148,131/148,131 file OK sau khôi phục; 0 missing/extra/mismatch | 2026-12-03 | Tác nhân Devin | Tool mới: `tools/inventory/verify_checkout.py` |
| D2.01E.02 | Nguyên nhân sai lệch V2.01D: 64,207 file 0-byte/sai nội dung do copy bị lỗi (không phải sparse checkout, không phải Git LFS — `.gitattributes` upstream không dùng LFS); thêm 2 dotfile thiếu | 2026-12-03 | Tác nhân Devin | Khôi phục từ Git objects, không tải lại repo |
| D2.01E.03 | Khôi phục 64,209 file byte-perfect từ blobless clone tại `/tmp/dr_recover/repo` (cùng pinned rev f82d603); SHA-256 toàn bộ file khôi phục lưu tại `content-local/sources/daddyraegen/f82d603-integrity.json` | 2026-12-03 | Tác nhân Devin | 375,173,239 bytes; persistent dir không bị xóa |
| D2.01E.04 | 7 thư mục mục tiêu khớp chính xác expected files+bytes (unit_animated_csv 53,450/200,394,119 B; unit_icons 3,953; unit_illustrations 3,952; unit_bundles 1; vc_animated_csv 720; vc_bg 6; vc_frame 6) | 2026-12-03 | Tác nhân Devin | Khớp bảng expected của owner |
| D2.01E.05 | animated_gifs (37,968 file, 1.5 GB) là GIF preview, KHÔNG phải animation input; input thật = sprite sheet PNG + animation CSV + cgg frame table | 2026-12-03 | Tác nhân Devin | Ghi nhận cho V2.08 asset processing |
| D2.01E.06 | Cả 11 regional native-form ID collisions được xác nhận (8 `regional_collision` + 3 cặp `regional_only` trong data.json); mọi ID có đủ sprite/icon/illustration | 2026-12-03 | Tác nhân Devin | Catalog cross-check 65,376+1,080+10,882 refs: 0 missing |
| D2.01E.07 | Elvlin rev39: inventory 591 ndjson/367 unique tables trên 32 packs; evidence King Mog, Dark Visions, Clash of Wills, gacha, story, maps có mặt; step-up/pity/raid mapping UNVERIFIED; audio .acb/.cpk chưa decode | 2026-12-03 | Tác nhân Devin | Báo cáo local: `content-local/reports/v201e-elvlin-inventory.{md,json}` |
| D2.01E.08 | Không acquire thêm nguồn: lyrgard/ffbeEquip và dsxragnarok/FFBE-sprite-sheet-assembler là reference-only; không gap nào được chứng minh cần thiết; spriters-resource.com ACCESS_BLOCKED (HTTP 403 — access failure, không phải kết luận rights; D2.01F.04 đính chính) | 2026-12-03 | Tác nhân Devin | Gap matrix trong SOURCE_ACQUISITION_PLAN |
| D2.01E.09 | Backup scanner: SAFE_METADATA allowlist mở rộng explicit cho 5 provider manifests + `content-local/sources/snapshots/*.json` (glob single-segment validated); không mở rộng third-party dirs | 2026-12-03 | Tác nhân Devin | `tools/backup/scanner.py` |
| D2.01E.10 | uploader: `verify_upload` dùng remote ref (fetch trước, so SHA-256 nội dung remote); `upload_recovery_index` khử trùng snapshot_id giữ status tốt nhất; `sync_with_remote` ff-only trước upload; `verify --snapshot <id>` | 2026-12-03 | Tác nhân Devin | Sửa remote index stale/duplicate của snapshot ba12cdb9 |
| D2.01E.11 | `.gitignore`: ignore `content-local/reports/*.json` (report 593 MB của V2.01C không được commit vào Git công khai) | 2026-12-03 | Tác nhân Devin | Bảo vệ repo public |
| D2.01E.12 | Tests mới: 10 verify_checkout + 6 backup V2.01E + 1 identity-collision; sửa IndentationError có sẵn ở `tests/test_audit_tools.py` dòng 1 | 2026-12-03 | Tác nhân Devin | Tổng 123 tests pass |
| D2.01E.13 | Backup run 1 fail verify: `backup-journal.json` mutate trong chính run nên SHA-256 staged ≠ scanned; quyết định loại journal khỏi eligibility (local-only state), remote discovery qua sanitized manifests + recovery-index | 2026-12-03 | Tác nhân Devin | Snapshot cf4a31ee đánh dấu verification_failed trung thực |
| D2.01E.14 | Đảo thứ tự backup: verify remote SHA-256 TRƯỚC khi upload snapshot manifest + recovery index, để `verified` chỉ publish sau xác minh thật; index khử trùng ID | 2026-12-03 | Tác nhân Devin | Snapshot 20f1520f verified, remote commit 7a81ea50 |
| D2.01E.15 | Backup V2.01E hoàn thành: snapshot `d6762f3d`, 1,150 files, 490.05 MB total eligible, 94.25 MB incremental uploaded, remote index 11 snapshots unique (ba12cdb9 verified) | 2026-12-03 | Tác nhân Devin | Remote: FFBE-Remastered-Data@ca9d4f79 |

---

## 8. Quyết định V2.01F (Final Acquisition Verification and Exit Gate)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01F.01 | Xác minh cả 5 provider trên persistent storage: Elvlin 32/32 archives SHA-256 + 18,090/18,090 extracted members khớp inventory; aEnigmatic GL 32/32; aEnigmatic JP 29 verified + 1 deduplicated; DanUgore 32/32; DaddyRaegen 148,131/148,131 Git tree entries | 2026-12-03 | Tác nhân Devin | Tool mới: `tools/inventory/verify_sources.py`; report `content-local/reports/v201f-provider-verification.json` |
| D2.01F.02 | JP `summons_stat_patterns` không phải file thiếu: nội dung byte-identical với GL entry (cùng SHA-256 `9252389…`, 1,189 B) — downloader dedup theo digest; 30/30 logical entries JP được bao phủ | 2026-12-03 | Tác nhân Devin | Giải quyết ambiguity tồn đọng từ V2.01C |
| D2.01F.03 | Sinh SHA-256 inventory đầy đủ của DaddyRaegen persistent source: 148,131 files / 3,596,307,289 bytes, 0 errors → `content-local/sources/daddyraegen/f82d603-sha256.json` (backup-eligible SAFE_METADATA) | 2026-12-03 | Tác nhân Devin | Không chỉ file đã recover |
| D2.01F.04 | Đính chính phân loại spriters-resource.com: HTTP 403 là ACCESS_BLOCKED (access failure), KHÔNG phải bằng chứng rights restriction; rights status = UNRESOLVED | 2026-12-03 | Tác nhân Devin | SOURCE_ACQUISITION_PLAN + D2.01E.08 corrected |
| D2.01F.05 | `verify_checkout.py` fail-closed: từ chối tree inventory rỗng/lỗi format, duplicate path, unsafe path (`..`, absolute), mode/type/SHA không hỗ trợ, file không đọc được (category `unreadable`) | 2026-12-03 | Tác nhân Devin | +7 regression tests (16 total) |
| D2.01F.06 | Relationship validation: 7,941 catalog entries → 77,651 unique asset refs: 0 missing/0 empty; 16,228 images header-valid; 61,422 CSVs readable (61,268 ok; 154 `frame_bounds_unresolved` ghi nhận cho V2.08 — chủ yếu biến thể format monster_cgg) | 2026-12-03 | Tác nhân Devin | Tool mới: `tools/inventory/validate_relationships.py` |
| D2.01F.07 | CGG frame-table format: header 2–3 fields + N×11-field records; source-rect offset không được upstream tài liệu hóa → validator thử mọi offset, chỉ fail khi không interpretation nào khớp sheet bounds | 2026-12-03 | Tác nhân Devin | 154 file unresolved = nghiên cứu format V2.08, không phải corrupt |
| D2.01F.08 | 11 cặp GL/JP `regional_collision` (22 unit_master entries) xác nhận: mỗi cặp có asset_files riêng biệt, đầy đủ, tồn tại trong `regional_units/gl|jp/`; 21 `unresolved_asset_only` IDs ghi nhận là gap đã biết | 2026-12-03 | Tác nhân Devin | unit_master.json: shared 2,880 / regional_only 1,041 / collision 22 / unresolved 21 |
| D2.01F.09 | Backup growth fix: loại `content-local/sources/snapshots/*.json` khỏi payload eligibility (local snapshots chỉ phục vụ journal/recovery-index local; remote giữ sanitized manifests qua uploader); SAFE_METADATA_PATTERNS để trống | 2026-12-03 | Tác nhân Devin | Ngăn snapshot-of-snapshot growth ~94 MB/run |
| D2.01F.10 | Safe-metadata content validation trong scanner: bắt buộc JSON-shaped, cấm credential-like keys/private-key material (full parse ≤64 MB, structural+substring scan trên file lớn hơn) | 2026-12-03 | Tác nhân Devin | Reject payload độc hại ngay cả trên allowlisted path |
| D2.01F.11 | Sửa regression do V2.01B gây ra: `data/import-approvals/registry.json` bị ghi đè sang acquisition-format trong khi importer cần `{schema_version:1, entries:[...]}` → merge document: `entries:[]` (importer) + `approvals:[...]` (acquisition); cả hai consumer đều fail-closed đúng | 2026-12-03 | Tác nhân Devin | `test_phase3_importer` 13F+4E → 22/22 pass |
| D2.01F.12 | Fix `uploader.commit_snapshot`: git in "nothing to commit" ra **stdout** không phải stderr → idempotent rerun (0 staged changes) bị báo fail; sửa cả 3 commit sites; +1 regression test | 2026-12-03 | Tác nhân Devin | Backup no-change run: 0.00 B uploaded, verified |
| D2.01F.13 | Backup V2.01F: snapshot `85eb66c4` verified — 1,144 files / 62.30 MB eligible (bounded, không còn snapshot-of-snapshot growth); fresh-machine recovery 1,144/1,144 SHA-256 OK | 2026-12-03 | Tác nhân Devin | Remote: FFBE-Remastered-Data@`281f9260` |

---

## 9. Quyết định V1 (tham khảo, bảo lưu)

| # | Quyết định | Ngày | Nguồn |
|---|-----------|------|-------|
| D1.00 | Định danh composite `kind:REGION:native_id@form` | 2026-11-25 | P01 source audit |
| D1.01 | Quyền gate `not_passed` cho mọi giai đoạn V1 | 2026-11-25 | P01–P07 audit |
| D1.02 | Nội dung runtime là `SYNTHETIC_FIXTURE` / `REMASTERED_DESIGN` | 2026-11-25 | P01–P07 audit |

---

## 10. Quyết định V2.02 (Raw Data and Asset Inventory)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.02.01 | Inventory index dùng SQLite local tại `content-local/inventory/inventory.db` (ngoài public Git, regenerate được); schema_version 1 với 6 bảng: files/datasets/table_stats/tables/evidence/hash_cache | 2026-12-03 | Tác nhân Devin | Research inventory, không phải runtime DB; source files immutable, không copy payload |
| D2.02.02 | `verify_sources.py` hardening: streaming SHA-256 member-vs-extracted cho Elvlin; duplicate/unreadable/same-size-corruption detection; strict manifest validation; DaddyRaegen verify theo pinned full revision `f82d603c…` qua persisted git-tree inventory `f82d603-git-tree.txt` (14 MB) — loại bỏ phụ thuộc `/tmp` và Git HEAD | 2026-12-03 | Tác nhân Devin | +20 regression tests; rerun: `v202-provider-verification.json` integrity_ok=true, 0 mismatches |
| D2.02.03 | Structured collector xử lý cả raw-JSON payload lẫn ZIP thật: aEnigmatic/DanUgore `*.zip` thực chất là JSON text → fallback parse trực tiếp; dict-of-dicts (ID-keyed) được nhận diện là record maps | 2026-12-03 | Tác nhân Devin | 94/94 datasets parsed; 0 unreadable sau fix |
| D2.02.04 | Dedup entries (JP `summons_stat_patterns`) resolve stats từ verified digest owner nhưng giữ row provenance riêng (`integrity=deduplicated`, `duplicate_of` trỏ owner) | 2026-12-03 | Tác nhân Devin | Không merge GL/JP theo numerical ID |
| D2.02.05 | Elvlin table inventory: 591 physical ndjson instances → 367 unique table names (108 multi-instance); overlay precedence giữa packs ghi UNVERIFIED; obfuscated fields không gán nghĩa | 2026-12-03 | Tác nhân Devin | Malformed: 2 files (17 lines) — ghi nhận, source immutable |
| D2.02.06 | Asset inventory metadata-only: 148,131 DaddyRaegen files categorize qua `category-map.json`; 85,953 images có width/height/has_alpha từ header; 3 lớp validation tách biệt (header/full/animation-usability) | 2026-12-03 | Tác nhân Devin | Không convert, không decode CPK/ACB; `animated_gifs/` = preview only |
| D2.02.07 | Evidence index EV01–EV10 + SM01–SM04: 11 PARTIAL / 3 UNVERIFIED (EV08, EV10, SM02); mọi source_refs trỏ table names đã verify; không bịa dates/rates/mechanics | 2026-12-03 | Tác nhân Devin | Status taxonomy theo MASTER_ROADMAP |
| D2.02.08 | Inventory DB và reports chi tiết giữ local-only (`content-local/`); remote backup payload không đổi — compact snapshot strategy V2.01F được bảo toàn | 2026-12-03 | Tác nhân Devin | Backup chỉ code + safe metadata đã validate |

---

## 11. Quyết định V2.03 (Exvius Offline Research)

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.03.01 | Reference pin: tag v0.1.93 → commit `34d997151f8c5cd7c66c8b66bf9efc045f18ba25` (verified qua GitHub API); sparse checkout `source/ release/ update/ data/` vào `content-local/research/exvius-offline/src` — ngoài public Git, không re-download data packs | 2026-12-04 | Tác nhân Devin | ~908 MB local; APKs ~353 MB có thể reclaim sau này |
| D2.03.02 | Kết luận architecture: Exvius Offline = patched original GL v9.0.0 client (apktool smali: neuter billing/Google login, rewrite URL.openConnection→LocalGameBridge) + Chaquopy Python engine (`server/` ~23.7k LOC) + Java bridge; KHÔNG phải standalone engine | 2026-12-04 | Tác nhân Devin | ARCH-01/02/03/05 SOURCE_CONFIRMED |
| D2.03.03 | Ba track song song ghi nhận: GL release (smali+Chaquopy), JP Memorial (Frida Gadget hooks + local_connection.js), PC server_app (Python engine + Rust/egui launcher) | 2026-12-04 | Tác nhân Devin | ARCH-06/07 |
| D2.03.04 | Gacha: mọi rates/pools là AUTHORED/community ("transmitted, never shipped") — KHÔNG trình bày như retail; banner identity một phần shipped; provenance per-file trong `_meta` | 2026-12-04 | Tác nhân Devin | GACHA-01…07; ảnh hưởng trực tiếp SM01–SM04 |
| D2.03.05 | Battle: combat chạy trong original client; server chỉ resolve content (JP battle-oracle chain lottery→group→parts→skills; GL thiếu BattleLotteryMstList → server-side); damage formulas = HYPOTHESIS → V2.04 | 2026-12-04 | Tác nhân Devin | BAT-01/02/04 |
| D2.03.06 | Overlay precedence CONFIRMED trong code: cdn_overlay trước cdn_root; patched MST .dat dưới bumped version; row-level restored merge in-memory; pack→table precedence vẫn UNVERIFIED | 2026-12-04 | Tác nhân Devin | DATA-03/04/07 |
| D2.03.07 | Save: per-slot JSON SCHEMA_VERSION=2 (live/ephemeral/frozen + overlay), derived-never-stored, client shared_prefs gamedata.xml registry; atomicity UNVERIFIED | 2026-12-04 | Tác nhân Devin | SAVE-01…04 |
| D2.03.08 | Evidence registry: `docs/v2/research/exvius-offline/evidence_registry.json` 61 claims + `tools/research/evidence_registry.py` (validate/stats/query) + 14 tests; statuses SOURCE_CONFIRMED/DOCUMENTED/DATA_SUPPORTED/HYPOTHESIS/UNVERIFIED/UNAVAILABLE | 2026-12-04 | Tác nhân Devin | 43/8/5/1/4/0 |
| D2.03.09 | Adaptation matrix: PRESERVE data/evidence patterns; ADAPT selectors/save/precedence; REDESIGN client+protocol+gacha rates+Event Center; Vortex KHÔNG thay EV01–EV10 owner requirements | 2026-12-04 | Tác nhân Devin | REMASTERED_ADAPTATION_MATRIX.md; không phải quyết định design cuối (V2.05) |
| D2.03.10 | Đính chính V2.02 doc: raw-JSON `.zip` chỉ áp dụng cho aEnigmatic GL/JP + DanUgore entries; Elvlin archives là ZIP thật | 2026-12-04 | Tác nhân Devin | V2.02_RAW_DATA_INVENTORY.md |

## V2.04 — Original FFBE Mechanics Research (2026-12-04)

- Mechanics registry uses two independent axes: `origin` (ORIGINAL_RULE / REMASTERED_ADAPTATION / CUSTOM_EXTENSION) and `verification` (VERIFIED / PARTIAL / UNVERIFIED / UNAVAILABLE); enforced by validator + tests (non-original cannot be VERIFIED).
- All retail gacha rates/pools/pity recorded UNAVAILABLE — server-transmitted, never shipped; Elvlin rates explicitly non-original.
- Community damage formula chain adopted as PARTIAL pending per-constant table decode (V2.07) — no constants invented.
- Unsupported effect codes must not be treated as no-ops; token decode deferred to V2.07, CGG frames to V2.08.

## V2.05 — Game Design Document (2026-12-04)

- Mechanics registry sources upgraded to structured `{ref, class}` evidence classes; VERIFIED now fails closed without shipped_data/official_doc/reproducible_observation source.
- MEC-SAVE-01 and MEC-ECO-02 relabeled REMASTERED_ADAPTATION (registry origins now 24 ORIGINAL_RULE / 2 REMASTERED_ADAPTATION / 1 CUSTOM_EXTENSION).
- TABLE_RECONCILIATION.md added: many V2.04-cited table names absent from acquired sources (server-transmitted); authoritative counts recorded; "unavailable in acquired sources" distinguished from permanently unavailable.
- Chain/jump/killer caps documented as base caps, increasable — not immutable.
- GDD: all gacha rates/pity/economy numbers PROPOSED pending owner approval; provisional battle rules PR-* labeled; no original-fidelity overclaims.

## V2.06 — Canonical Data Architecture (2026-12-04)

- Runtime storage decision: canonical definitions as versioned JSON under `data/canonical/` (diffable, Godot-native); SQLite deferred pending V2.07 query evidence; research inventory DB stays research-only.
- Identity format unified on V1 `kind:REGION:native_id@form` extended with SHARED/CUSTOM/UNKNOWN regions; GL/JP collisions never merged.
- Content packs fail closed on rights: runtime_usage requires local_research + explicit grant; CUSTOM packs restricted to `custom_*` refs.
- Conflict policy: deterministic rules, quarantine over silent choice, append-only resolution history; no last-write-wins.
- All GDD scope retained (TMR/STMR/Esper/NV/BS/VC/endgame/collab) as schema entities even where providers lack tables.

## V2.07 — Data Normalization (2026-12-04)

- Normalized output is research-level: records carry canonical identities + complete `native_fields`; zero records promoted to schema-valid canonical (required fields pending) — honest PARTIAL, no VERIFIED inflation.
- Elvlin unmapped tables (~150) skipped+reported rather than mis-typed; only ELVLIN_TABLE_KIND-mapped tables normalized.
- Overlay/multi-instance variants preserved as separate records (no merge); cross-region collisions never merged.
- equipment→weapon mapping is a known simplification pending category split.
- `strlist` field type added; tag-like lists separated from id lists; unresolved marker rejected for required fields; VERIFIED-equivalent checks fail closed.

## V2.07.5 — Canonical Normalization Completion (2026-12-04)

- Shard-per-source output (`<entity>/<provider>__<dataset>__<pack>__<REGION>.jsonl.gz`) with atomic tmp+rename; state v2 tracks sha256+mapping_version+shards; missing shard invalidates skip. No append mode anywhere — forced rebuilds/incremental/interrupted runs produce equivalent logical output.
- Elvlin NDJSON: per-pack shards preserve all overlay variants (591 instances → per-pack files, never merged). Native ID = first-column value (mst PK convention, `id_basis` recorded) else deterministic locator `TABLE_<sha>`; unresolved identities quarantined, never invented. Region JP (JP client data).
- New `equipment` entity (schema v2) for sources where weapon/armor/accessory split is not evidenced (Elvlin F_EQUIP_ITEM_MST); aEnigmatic/DanUgore equipment IS split by slot/type evidence.
- DaddyRaegen catalogs actually processed: 7,952 subject rows → 137,544 asset records (spritesheet/animationsequence/icon/illustration) + `asset_index.jsonl.gz`; 0 missing files; 21 unresolved_asset_only preserved.
- Rights: `data/canonical/authorizations.json` registry created (empty); pack runtime_usage evidence must resolve to a registry grant — self-declared evidence now rejected.
- Canonical mappers (canon-3): aEnigmatic 32 datasets + DanUgore 17 datasets emit real schema fields (unit/unitform/unitstats/ability/magic/passive/limitburst/effect/item/weapon/armor/accessory/materia/recipe/visioncard/esper/esperboard/enemy/enemyskill/aiaction/mission/world/town/dungeon/reward/abilityenhancement/leaderskill/latentability/braveshift/unitselector/battleruleprofile/questobjective/growthcurve). Unmapped → research class, never guessed.
- magic.ability_ref convention: co-generated ability shell (kind="magic", form=base) so the required ref resolves — documented, not fabricated source data.

## V2.08 — Asset Viewer & Reconstruction (2026-12-05)

- CGG/CGS reconstruction implemented in Python (`tools/assets/cgg.py`) per dsxragnarok format spec: per-part offsets/flips/opacity composited at native pixel size, 60fps timing, atomic strip output. No uniform-grid slicing.
- Viewer is dev-only (`game/dev/asset_viewer/`), excluded from both export presets (`dev/*` filter); launch via `tools/assets/launch_viewer.sh`.
- Monster/Vision Card/battle-bg subjects carry `no_region_evidence` → UNKNOWN region; GL/JP sharing never assumed without `identities[].server` evidence.
- Processed output stays under `content-local/viewer/` (gitignored); rights registry still empty → runtime_usage/redistribution BLOCKED; viewer is local-research mode only.
- AnimationSequence `frames[]` intentionally left empty (no spriteframe entities yet); `timing{frame_count,total_duration}` added instead — honest, no dangling refs.
- CPK/ACB/USM remain undecoded (documented unsupported); sprite/animation path prioritized.

## V2.09 — V2 Foundation & Crimson Eclipse (2026-12-05)

- Default launch now opens V2 (`v2/app/v2_boot.tscn`); V1 preserved as archive, reachable explicitly.
- Crimson Eclipse implemented as code-built Theme (`crimson_theme.gd`) + bundled OFL fonts — no .tres authoring, single source of palette truth.
- Backdrop uses precomputed radial ImageTexture + polygon crystals — GradientTexture2D proved unreliable in Compatibility renderer (rendered opaque white); avoided.
- Content packs gated by schema_version + md5 + authorization registry; only `project_owned` synthetic pack ships in runtime.
- Save/settings fully isolated from V1 (`user://v2/`), atomic writes, version fields.
- Dev args (`--v2-screen`, `--shot`, `--v2-bench`) kept for QA; harmless in production.

## V2.10 decisions
- Canonical synthetic ids use region token `CUSTOM` (`unit:CUSTOM:ember@5` form ids on unitforms) — project-owned, cannot collide with GL/JP native ids.
- Stat display = base + growth*(level-1), explicitly provisional; original FFBE formulas remain unclaimed pending evidence.
- `project_owned` rights auto-allowed only inside `res://v2/data/`; elsewhere requires registry grant (contract v1 `authorizations[].grants.runtime_usage`, shared with tools/data_architecture/packs.py).
- Pack integrity = SHA-256 of pack.json (`pack_sha256` mandatory); MD5 kept as secondary field only.
- On-demand animation bake runs `tools.assets.build_viewer bake` in a Godot Thread with fixed argv (no shell, no manifest-supplied commands).

## V2.11 decisions
- CGG rotate treated as centi-degrees (PROVISIONAL, flagged in meta); blend_mode!=0 unsupported-but-rendered-normal; anchor preserved as pivot metadata (exact semantics unevidenced).
- ffbe-strip-2: shared animation canvas + union crop + pivot = stable ground alignment; pages ≤4096px.
- Loop/one-shot policy is project-defined (LOOPING = idle/ready/move); not claimed as original FFBE behavior.
- Cache root default `content-local/`; secondary volume opt-in via `storage set` — never silent fallback for large writes.

## V2.11.1 decisions
- Bake worker = managed subprocess + report file, not Thread+OS.execute: cancellable, join-free, no "Thread destroyed" warning possible.
- `/proc/<pid>/stat` liveness (zombie-aware) replaces `OS.is_process_running` for spawned workers — avoids engine error spam on reaped pids; non-Linux falls back to OS API.
- Missing-clip playback now enters explicit fallback state instead of silently continuing the previous animation (contract change; smoke test updated).
- Pivot applied at render time as frame-local `pivot_x + frame.x` → stable ground anchor; pivot remains metadata-only in strip JSON.
- Character families are NOT grouped by name alone — no evidenced relation in source; records stay distinct with distinguishing labels.
- monster_cgg 154 unresolved CSVs = unsupported format variant (bounds-invalid under documented semantics); kept explicit unsupported, never clamped.

## V2.11.1a decisions
- Auto Reconstruct removed entirely (owner decision) — selection never triggers background work; manual Reconstruct/Rebuild + batch queue only.
- Batch pipeline = `tools/assets/asset_jobs.py` + SQLite (`jobs.db`), NOT one process per animation; pause policy = active job completes, no new scheduling.
- `bake_anim` validates only CGG frames referenced by the animation's CGS timing — unused broken source rows must not block valid animations.
- Character families grouped ONLY by evidenced linkage (`unit_id`/`character_reference`/`is_shift_form` in `unit_identity_sources.json` + normalized unitform rarity); never by name alone.
- 21 unresolved asset-only IDs confirmed absent from ALL local metadata (unit_master, identity sources GL/JP/translated/datamine, legacy lookup, normalized unit/unitform/unitstats across aEnigmatic/DanUgore/Elvlin) → remain `unresolved_asset_only`.
- CGG bound violations root-caused to incomplete sprite-sheet exports (atlas regions missing from shipped PNG) — classified `invalid_frame_bounds`, never clamped.
- Full-catalog batch requires explicit owner start; scan is read-only on sources/caches.

## V2.11.1b — Hotfix decisions (2026-12-05)

- Viewer strip validation must mirror `build_viewer._cache_fragment` exactly: `ffbe-strip-1` → direct PNG sha256; `ffbe-strip-2`/page_files → combined per-page digest. A single digest algorithm for both formats falsely rejects every legacy cache.
- Animation selection state uses an explicit `selected_anim_key` (exact `<variant>:<anim>` manifest key), never the OptionButton index; post-bake reload matches the exact key only and auto-plays only when the requested clip verifiably loaded (`current_anim == key && _has_clip()`).
- `/proc/<pid>/stat` must be read with `FileAccess.get_line()`, never `get_as_text()` (procfs reports size 0).
- Rain `unitform__100023205` caches are VALID strip-1 — the "corruption" was a viewer validation bug; no cache repair or deletion was performed.
- Intermittent rendered-GUI failures are only closed after ≥3 consecutive clean rendered runs plus a subject sweep; headless-only PASS is not acceptance evidence.

## V2.11.1c decisions (2026-12-05)

- Cache root chuyển sang secondary SSD `/run/media/tuan/New Volume/FFBE-Remastered-Cache` qua `cache_config.json` (single storage authority); NTFS-3g(ntfs3) đủ an toàn cho SQLite WAL/flock/atomic rename — toàn bộ viewer dir (manifest+jobs.db+baked) đặt trên SSD, không split.
- `character_reference='0'` là PHỦ ĐỊNH liên kết, không phải "không có dữ liệu" — xung đột vùng (0 vs nonzero) → không group theo cref, fallback family_id; quan hệ không chứng minh được giữ unresolved, không merge theo tên.
- Batch execution bounded theo run (`--limit`), KHÔNG xóa pending; "Entire eligible queue" luôn cần confirmation dialog; overshoot ≤ worker count là by-design.
- `limit_reached` là state riêng trung thực (resumable), không gọi là interrupted.
- Scan staleness = jobs.db mtime hoặc baked max-mtime mới hơn scan timestamp → cảnh báo, không tự rescan.
- Ước tính storage/duration luôn label "(est.)"; reserve 20 GiB giữ nguyên.

## V2.11.1d decisions (2026-12-07)

- CGS `delay=0` = 0 đơn vị hiển thị ở 60fps → frame KHÔNG BAO GIỜ hiển thị trong nguồn gốc; parser skip các row này (trung thực với dữ liệu gốc), reject `delay<0`, và báo "no displayable frames" khi toàn bộ row đều zero-delay. Không fabricate timing.
- CGG frame `count=0` (part rỗng) là placeholder nguồn; `_frame_placements` báo "no displayable parts" thay vì sentinel `-2147483648`; `MAX_CANVAS` 2048→4096 cho canvas limit-attack lớn hợp lệ; `bake_animation` refactor two-pass streaming (giới hạn RAM, ALGO_VERSION giữ 2 — output bytes không đổi trên clip nhỏ, đã verify deterministic).
- Frame bound violations (rect ngoài sheet) là defect NGUỒN (atlas export thiếu region) — KHÔNG clamp để đạt bake thành công; giữ `invalid_frame_bounds`, animation ở trạng thái unavailable.
- `unsupported`/`precondition` là PERMANENT error — `enqueue --scope retry` không tự requeue; repair path là fix code + requeue thủ công có chọn lọc, không blind-retry 72 jobs.
- Cache integrity audit (`tools/assets/cache_audit.py`) validate theo `algo_version`/format: 886 clip `ffbe-strip-1` legacy thiếu pivot/canvas fields được phân loại riêng, không tính invalid — tránh lặp false-corruption bug của V2.11.1b.
- CG Limit Burst cinematic = presentation asset riêng (USM trong CPK `LBMovie*`), KHÔNG phải sprite cache và KHÔNG phải battle-mechanics input; runtime cinematic hoãn sang V2.13 (A–H); mọi USM/CPK/ACB decode giữ local, provenance bắt buộc.
- V2.13 roadmap mở rộng: Battle Effects + Limit Burst + CG Cinematic System với 8 phân mảng A–H; Audio System tương lai bao trùm SFX/BGM/voice/cinematic audio — tất cả là đề xuất chờ owner phê duyệt.

## V2.12A decisions (2026-12-13)

- Canonical combat output là DERIVED local-only data (`content-local/combat/`, gitignored) — code/schema/registry/tests/docs mới là deliverable commit; restricted normalized data không bao giờ vào Git/backup.
- ID collision policy: cross-provider/source collisions disambiguate deterministic theo `(provider, source_path)` sort order + sha1-6 slug trong form slot; same-source collapsed rows (elvlin per-level tables) → `__rowN` theo occurrence order. KHÔNG merge, KHÔNG bịa semantics cho dimension bị collapse; `provenance.line` giữ traceability.
- Effect decoder trung thực: `effects_raw` shape VERIFIED_SOURCE; per-opcode semantics chỉ đăng ký khi có source evidence — hiện 0 entries, mọi opcode UNKNOWN + raw params preserved, không bao giờ no-op. `text_evidence` giữ nguyên, không giả định positional alignment.
- Missing ≠ zero: field vắng mặt trong source giữ vắng mặt; `null` chỉ khi source mang null.
- Hit-sequence semantics PROVISIONAL (structure verified); damage formulas vẫn community-derived — data coverage không được claim là mechanic correctness.
- Battle engine/UI KHÔNG implement trong V2.12A; dừng sau milestone, không merge/tag.

## V2.12A.1 — Combat Semantics & Data Integrity (`664469d`)

- Opcode semantics chỉ đăng ký khi có **cross-source evidence** (aenigmatic effects_raw ↔ danugore structured params): 372/626 triples có params evidence; registry v1.1.0 = 83 VERIFIED_CROSS_SOURCE / 50 COMMUNITY_DERIVED / 239 PROVISIONAL / còn lại UNKNOWN. Không promote community-derived lên verified khi thiếu evidence.
- Same-source collapsed rows: key bằng `provenance.line` (`__lineN`) thay `__rowN` — deterministic theo source row, không phụ thuộc traversal order.
- Per-level data: combat layer tự emit `CombatLimitBurst` variants per level (level_data raw preserved) thay vì chỉ trỏ `level_refs` tới id không tồn tại — sửa referential integrity ở data layer, không đụng normalization upstream.
- Dangling refs classify theo cause (`region_gap`/`native_id_absent`) — không merge GL/JP chỉ vì numeric id trùng; research-class records giữ unresolved và bị engine profile reject minh bạch.
- Engine-ready profile tách biệt khỏi canonical catalog: record research/unsupported KHÔNG executable; mỗi record expose eligibility + rejection reasons. Không force CKR advanced mechanics vào subset đầu.

## V2.12A.2 decisions (2026-12-13)

- CGG `rotate` là **degrees thường** (chỉ ±90/180/270 trong toàn catalog 6.57M parts), KHÔNG phải centi-degrees — sửa theo evidence của reference assembler + Jimp rotate semantics.
- `blend_mode=1` = additive-style premultiplied-alpha layer (reference `Image.js::blend()`), áp dụng TRƯỚC flip/rotate/opacity; `blend_mode=2` giữ unsupported + provisional flag.
- limit_move/jump/dead/dying/move là pose stubs nguồn (~95% units 1-row CGS) — motion do battle engine cung cấp; không fabricate frames.
- `discover_anims` báo `no_timing_data` cho CGS zero-displayable (delay=0 toàn bộ) thay vì bake failure.
- Combat data (V2.12A/A.1) không đụng; dependency ghi nhận: battle engine phải treat các anim pose-only.

## V2.12A.3 decisions (2026-12-13)

- Zero-delay CGS (toàn bộ rows delay=0) + provider GIF tồn tại → status `gif_only`, bake qua provider_gif path — recovery tổng quát theo rule, không hardcode unit; chỉ đúng 21 slot Zell trong toàn catalog.
- Animation mà MỌI CGS row trỏ tới CGG frame count=0 → bake clip transparent 1x1 (`all_frames_invisible`), giữ nguyên delay nguồn — phân biệt VERIFIED_INVISIBLE với missing; không fabricate timing.
- `gif_only` clips là provider render, không phải CGG reconstruction — ghi rõ trong meta (`source_kind=provider_gif`), battle engine ưu tiên CGG clip khi có cả hai.
- 6 invalid_frame_bounds không có GIF fallback (5 enemy no_region_evidence + Gilgamesh WOTV) giữ SOURCE_MALFORMED — không clamp/crop để "chữa".

## V2.12B cinematic inventory decisions (2026-12-14)

- Cinematic inventory là READ-ONLY discovery trước V2.12B: CPK TOC parsing + USM extraction + ffprobe + MST joins; mọi payload/report/extract ở `content-local/` (gitignored), chỉ tool + doc summary vào Git.
- Mapping cinematics chỉ qua MST table keys (`q4f9IdMs`, resource/map ids, summons.zip beast ids) — KHÔNG filename guessing; unit/LB/beast/story joins đều traceable về original identifiers.
- USM = CRI container, mpeg1video 640×1136 + ADX/HCA audio; Godot 4.8 không hỗ trợ USM → derived Theora/OGV conversion là local-only build asset, USM nguồn giữ nguyên không sửa.
- 5 LB cinematic USM được game tables tham chiếu nhưng vắng trong snapshot (event/JP packs chưa acquire) → runtime bắt buộc missing-cinematic fallback, không fabricate footage.
- Cinematics không block V2.12B; runtime integration (registry, triggers, skip/replay, settings) giữ nguyên scope V2.13 A–H chờ owner phê duyệt.

## V2.12A.4 decisions (2026-12-14)

- ACB audio treated as first-class source containers (CRI `@UTF` tables, same parser family as CPK); decode via locally-built vgmstream-cli — established permitted decoder, no encryption bypass.
- Derived audio = OGG Vorbis split at verified HCA loop points (intro/loop/full); PCM SHA-256 dedup; lossy transcode accepted only for derived preview media — original ACB bytes untouched.
- `F_EFFECT_GROUP_MST.h9UFW3qt` proven to mix effect names and sound names → bindings kept only when resolving to a real stream or `se_*` convention; per-animation frame timing stays UNVERIFIED (no source data) rather than invented.
- LB id space == unitform id space verified empirically (112/112 CG units) enabling `limitburst_sound` bindings; timing class `action_level_unverified`.
- GDScript `or` returns bool, not operand — all catalog/viewer fallbacks use explicit `is`/null checks.
- External SSD below 20 GB guard from unrelated volume growth — reported to owner; no project/source data deleted.

## V2.12A.5 decisions (2026-12-14)

- resource_bgm "missing" was a naming defect: tables use logical stems, banks ship `Ver<N>_` prefixes — deterministic 1:1 suffix resolution verified (735/735, 0 ambiguous) → VERIFIED_CROSS_SOURCE, not MISSING.
- Effect-group SE names are UPPERCASE in MST vs lowercase stream names — case-insensitive cue matching; PROVISIONAL residue reduced 182→8.
- `Ver36_SE.acb#240` failure was a >255-byte generated filename, not corrupt audio — bounded naming + hash; decode coverage now 100%.
- Character voices confirmed absent from common_lang snapshot (only enemy-bark/meow `mhxr_*_vo_*` streams) — reported as source limitation.
- `.bmb` effect binaries contain no audio references; only battle-script `.acb,<param>` pairs offer timing-ish data — preserved raw as `script_param`, units unverified. No frame-level timing fabricated.
- Animation SE sync shipped as opt-out "Sync SE" action-level preview only; frame timing remains UNVERIFIED.
- 5 missing CG LBs + ffbe-cinematics duplicates left untouched pending owner storage/acquisition decisions.

## V2.12A.6 decisions (2026-12-14)

- Internal recovery copy deleted after full verification (UUID, file-list+size identity, SHA-256 sample, migration report, no unique files, no code refs). External SSD is now sole local copy — documented in PROGRESS_TRACKER.
- Stray `.acb.wav` intermediates (29 GB) deleted: regenerable from pinned ACBs via vgmstream; runtime uses cache OGGs only. `audio_convert.py` already writes `.work` under cache root, not source tree.
- `ffbe-cinematics/` deleted entirely: 214/214 USMs SHA-256-identical to CPK members; regeneration path = `tools/assets/cinematic_inventory.py`.
- Backup snapshot manifests (`content-local/sources/snapshots`, 4.1 GB) retained — restore journal, not disposable.
- `content-local/viewer/baked` 137 MB legacy cache retained pending owner decision (unchanged from V2.11.2).
- Missing Asset Registry created as the single persistent record of source limitations.

## V2.12B decisions (2026-12-14)

- ACB cue names can carry `;`-joined aliases (`se_magic_death_1; se_magic_death_hit`) — catalog matcher splits on `;` and indexes each alias; resolved `SE_MAGIC_DEATH_HIT` → VERIFIED_SOURCE. `se_limitburst_bash_6_R` remains PROVISIONAL (no `_R` variant shipped; equivalence unverifiable).
- Enemy stats are encounter-scoped in FFBE source data (no canonical enemy stat table exists in any provider) — scenarios MUST supply explicit enemy `stats` blocks; labeled encounter data, never presented as canonical stats.
- Unit→ability linkage lives only in research-class learnset records — engine scenarios declare ability loadouts explicitly rather than joining research data silently.
- Damage formulas use the community-documented ATK²/DEF_eff chain (MEC-DMG-01/02/03, verification=PARTIAL) as `ffbe-provisional-1`; unresolved constants (level correction, weapon variance, rounding) are neutral profile params echoed in every breakdown. Community formulas are never labeled verified.
- Effect param positions are unverified upstream (`param_names=null`) — extraction heuristics are recorded per plan (`param_assumptions`) and per event; all derived numbers remain PROVISIONAL.
- Scheduling is a provisional sequential-round model; the real FFBE action queue is not restored. Event schema is designed so real scheduling layers on later without breaking replays.
- Unsupported/unknown effects reject the ENTIRE ability before any state mutation — no partial execution, no silent no-ops.

## V2.12D decisions (2026-12-14)

- Interactive play uses the engine's new step API (`step`/`submit_command`) rather than UI-side combat logic — presentation consumes typed events only; determinism preserved (step ≡ run fingerprints on all 10 scenarios).
- Event playback is queued and paced at action level (0.55 s/event, ×2 speed); per-frame animation→audio sync is UNVERIFIED upstream (no per-frame audio events in MST/CGS) — no invented timestamps.
- Actors without attack clips (idle-only enemies) get explicit placeholder + engine-driven lunge/flinch; death falls back to dim+tip pose. Missing clips are never silently substituted.
- `se_limitburst_*` per-character SEs exist but unit→SE mapping is unverified — LB uses generic `se_battle_limitopen/limitmax` cues only.
- No dedicated battle cancel/stop/doom SEs exist in the catalog — documented PROVISIONAL fallbacks (`se_battle_decide_1`, `se_special_status_down_1`) recorded as missing bindings in the coverage report.
- Battle backgrounds resolve from FFBE-Data `battle_bg` via `Image.load_from_file` (absolute cache paths are not importable resources).
- Scenario `commands` double as auto-battle scripts in interactive mode (`_interactive_ally_command`) — enables scripted demo battles without UI.
- `qa/v2.12d/` screenshots and `content-local` scenarios stay local-only; nothing third-party enters public Git.

## V2.12D.1 decisions (2026-12-14)

- battle_bg `.jpg` files are the canonical flattened composites (upstream `list.json` manifest lists only jpgs; ~960x1024 opaque). `.png` base files and `_N` suffixed files are SSBP RGBA texture layers — never standalone backgrounds. Catalog is composite-only.
- Several `*.png` battle_bg files contain JPEG data (mislabeled extensions verified by magic bytes) — `load_image_flexible` sniffs FFD8 and uses the JPEG decoder.
- PNG "composites" under 60% opaque (e.g. `battle_bg_chocobo*.png` overlays) are excluded from the catalog — they are sprites, not scenes.
- Background display is cover-fit **bottom-aligned** (aspect preserved, no stretch): FFBE compositions anchor the battlefield to the lower frame; portrait sources crop sky on 16:9 viewports — documented, reversible owner-taste decision.
- Scenario `battle_bg` field added (presentation-only hint). No canonical encounter→BG mapping exists in decoded data (verified: zero normalized-table references) — per-scenario assignments are curated, labeled PROVISIONAL in `qa/v2.12d1/BG_MAPPING_REPORT.md`.
- SSBP animated background overlays (1,259 stems) are NOT reconstructed — layer offsets unverified; static composite shown. Deferred to a future milestone.

## V2.12D.2 decisions (2026-12-14)

- Battle sprite ground anchor = frame bottom (lowest opaque pixel of the union crop), NOT the baked canvas-bottom pivot: the pivot sits a variable margin (median ~15% canvas height, max 61%) below the feet in every clip, so pivot-anchoring floated all sprites. Horizontal anchor stays the authored canvas bottom-center `pivot_x`.
- Actor scale is pixels-per-source-pixel (`source_scale`), constant across all clips of a unit — fixes action clips shrinking under per-frame fit-to-view. Per-actor clamp `MAX_SPRITE_H_FRAC=0.82` keeps heads on screen.
- Drawn frame region is clipped to the SCREEN (not the actor view) with the atlas region shrunk to match — lunging/limit sprites stay visible while travelling without full-screen transparent overdraw.
- Battlefield = absolute-positioned actor views on a shared ground line (GROUND_FRAC=0.855); allies left 5.5–45%, enemies right 55–94.5%; HUD strip below the ground line inside each view; log top-left, target panel bottom-centre.
- Engine `action_start` events now carry an additive `ops` summary (unique op names) so presentation can distinguish damage actions from heal/buff-only actions — no simulation change, replay fingerprints unchanged.
- Limit Burst audio uses VERIFIED_SOURCE `limitburst_sound` bindings keyed by unitform native id (F_LIMITBURST_MST == unitform id space); multi-SE records stagger ~0.4 s as an action-level approximation; unbound units fall back to generic `lb_open`.
- Missing clips render a small labelled "no clip" plate (PanelContainer), never synthetic art; verified-invisible clips render nothing.

## V2.12D.2 hotfix (2026-12-14)

- `battle_screen.gd` used nonexistent `Control.PRESET_BOTTOM_CENTER` → GDScript parse error → `goto_screen` failed → empty viewport (gray). Correct enum is `PRESET_CENTER_BOTTOM`. Lesson: QA runner mounts `V2BattlePresenter` directly and bypassed `battle_screen.gd`, so the smoke suite never compiled the screen script — new `battle_screen_smoke.gd` now loads every `*_screen.gd` and drives a real battle through the screen.

## V2.12D.3 decisions (2026-12-14)

- Allies mirror via runtime `flip_h` around the stand-point pivot; enemies keep authored orientation. Rationale: FFBE art is authored facing screen-left for BOTH sides (attack trajectories verified in source space); with allies left / enemies right, only allies need mirroring. No authored per-side facing flag exists in CGG/CGS metadata.
- Scale = one global px-per-source-pixel (`REF_SRC_H`) for every actor; per-actor clamp only at 1.6× viewport height (screen bound). The V2.12D.2 0.82 cap was a normalization bug — it equalized all large subjects.
- Foot anchoring uses a per-actor constant `foot_lift_src` (idle-clip measurement) instead of raw frame bottom — removes per-clip jitter without touching intentional airborne poses.
- Enemy animation coverage is a SOURCE catalog gap, not a runtime bug: `monsters.json` ships only `idle_animation`; `monster_atk_cgs_*` files exist uncataloged. Deferred to V2.13 (targeted catalog + bake), not fabricated.
- Visual effects deferred to V2.13: no battle effect→sprite bindings exist in any catalog (only `limitburst_sound` audio is VERIFIED_SOURCE); `ui_effect/` PNGs inventoried but unwired — wiring them would be fabrication.
- Demo recording uses `x11grab -window_id` matched by PID + PulseAudio sink monitor — game window + game audio only, no desktop/mic. `--v2-fs` fullscreen used for true 1920×1080.

## V2.12D.4 decisions (2026-12-15)

- Battlefield orientation restored to ORIGINAL FFBE layout: ENEMIES on LEFT (5.5%–45%), PLAYER PARTY on RIGHT (55%–94.5%). V2.12D.2/D.3 had sides inverted per PC-layout assumption; owner QA confirmed original orientation. FFBE unit AND monster art authored facing screen-left (attack trajectories verified in source space); enemies now mirror to face right toward party, allies keep authored orientation (already face left toward enemies).
- Formation-aware camera zoom: ONE global zoom factor for the whole battlefield, derived from tallest sprite height and each side's required span (sum of measured idle widths + gaps). When large enemies need room, the entire field pulls back uniformly — relative actor proportions are never changed per-actor. Floor limit `MIN_WORLD_ZOOM=0.18` ensures even raid-boss-scale subjects remain visible.
- Scale registry (`tools/assets/scale_registry.py` → `game/v2/data/scale_registry.json`) measures all baked subjects (unitform/enemy) for future reference. Confidence classes: SOURCE_NATIVE (measured from baked clips, all current subjects), VERIFIED_ORIGINAL (reserved for owner QA against original gameplay footage), APPROXIMATE (derived/fallback), UNKNOWN (no data). Registry contains measurements only, no copyrighted pixels.
- Sprite-only HUD layer: `V2BattleActorView.sprite_box` isolates sprite visuals from HUD (name/HP/MP/LB bars, status chips, floating text). Corpse fallback transforms only the sprite layer — HUD stays upright and readable (fixed V2.12D.3 regression where HP bars rotated and fell with the body).
- Flip transform bug: `_apply_frame()` caches untransformed `_draw_rect`; `_apply_flip()` uses cached rect instead of `get_rect()` (which returns POST-transform rect and fed the flip back into itself, flinging mirrored sprites off-screen). TextureRect uses `PRESET_TOP_LEFT` anchors instead of `PRESET_FULL_RECT` (offset_right/bottom interpreted relative to parent edges caused ~2x stretch).
- Formation layout with measured separation: `_place_row()` relaxation pass uses real idle extents (left/right from pivot) so adjacent actors keep (right edge of left) + gap + (left edge of right) clear. Bosses no longer silently overlap neighbours.
- Audio isolation QA hooks (`bgm_mute_at`, `--mute-bgm`, `--mute-sfx`) enable BGM-only/SFX-only/mixed demo recordings for verification. Does not affect simulation.
- QA artifacts in `qa/v2.12d4/` (local-only, not committed): 5 demo videos (~57 MB total), 37 screenshots across repro dirs. No third-party content enters public Git.

## V2.12D.5 — Synthetic stage and presentation boundaries (2026-12-19)

Keep combat state and replay rules unchanged. Derive screen positions from the current roster, reserve HUD space in every cell and fit only overflowing idle geometry. Keep alias and direction overrides explicit and empty by default. Retire enemies after one-shot playback or a timed fallback. Use disposable generated fixtures for output checks. Leave external catalogs, the local investigation and owner configuration outside the source commit.

## V2.12D.5 — Screen-level acceptance evidence (2026-12-19)

Use paired framebuffer comparisons for visibility and compare requested commands with observed engine events. Keep failed acceptance cases open even when regressions and CI pass. The disposable QA launcher isolates generated assets and does not consume the untracked facing registry.

## V2.12D.5.1 decisions (2026-12-19)

- Defeat events are owned by `V2BattleState.emit_unit_defeat()` — a per-unit `defeat_reported` latch cleared by the `alive` setter on revival. Every death source (direct damage, percent-HP ops, status ticks, lifecycle doom/poison) funnels through it; `status_death` remains informational and never plays a second cue.
- Command staging (`_pending_cmd` + `_pending_candidates`) is presenter-owned and immutable once confirmed: `pick_target` duplicates the dict, injects `target_uid`, validates against candidates, and only then clears pending state. Actor-view descendants are uniformly `MOUSE_FILTER_IGNORE` — the whole actor rect is one click target.
- Formation layout uses a single shared world scale for both sides, found by shrink-then-grow feasibility search over shelf-packed rows (packing is discontinuous in scale, so fixed-point iteration was replaced). Per-side `formation_info` exposes scale/rows/infeasible instead of silently normalizing actors.
- `BattleScreen` ordering is explicit: presenter is `move_child`'d to index 0 so screen-space panels always composite above the opaque battlefield.
- Verification honesty: `render`-mode padding probes are BLOCKED by a pre-existing environment issue (identical 30 failures on unmodified HEAD under both NVIDIA and llvmpipe on `:0`); reported as such rather than claimed as a pass.

## V2.12D.5.1 follow-up (2026-12-20)

Reserve a constant battlefield area across menu states because actor depth can override sibling order. Keep staged candidates private and close both target paths on successful submission. Skip prior corpses in status processing and exempt the unique death event from the generic audio cooldown so simultaneous defeats remain audible. Measure native viewport pixels independently of window-manager sizing.

## V2.12D.5.2 — Owner QA (2026-12-20)

Battle input availability is independent of footer visibility. Keep party slots in groups of three by column. Sort a presentation copy of enemies by measured idle area and UID. Try a spanning cell for a large enemy before reducing the common world scale. Reserve HUD widths from font metrics independently of body dimensions. Check actual framebuffer fills, numeric captures and recordings alongside geometry and deterministic replay.

## V2.12D.5.3 — 2026-12-21

Theo bản vẽ của chủ dự án, hậu tuyến địch nằm bên trái. Dành vùng này cho nhóm có diện tích thân hiển thị lớn nhất, dùng toàn bộ khung hình và HUD để tính khoảng cách. Xếp quân hỗ trợ từ trên xuống ở bên phải khi đủ chỗ. Giữ nguyên UID, thứ tự chiến đấu, vị trí khi chết và hồi sinh, tỉ lệ chung và quy tắc đội hình người chơi. Dừng ở V2.12D.5.3 để chờ duyệt.

## V2.12E — 2026-12-21

Chỉ bật AI khi kịch bản khai báo `ai.profile`. Giữ chế độ tấn công và luân phiên cũ. Hai đường chạy dùng chung bộ kiểm tra trạng thái và lệnh. Khi bằng điểm, chọn theo thứ tự kỹ năng rồi thứ tự đội hình chiến đấu, không rút thêm số ngẫu nhiên. Giai đoạn mặc định không lùi khi hồi máu. Đếm hồi chiêu theo số hành động thành công của từng UID. Dùng số thứ tự hiệu ứng trong trận để phát lại ổn định. Chỉ StatusResolver phát sự kiện áp dụng và giải trạng thái để tránh lặp âm thanh. Không thay đổi công thức, giao diện hoặc lịch hành động.

## V2.12E.1 — 2026-12-22

Giữ nguyên bộ chọn AI và công thức chiến đấu. Tăng độ bền của hai trận kiểm thử, hiển thị sự kiện theo thứ tự phát và đọc giai đoạn từ bộ nhớ của từng UID. Chỉ sắp xếp bản sao dùng để vẽ. Dùng diện tích thân, điểm chân, chiều rộng HUD và một tỉ lệ chung để bố trí. Khi hai hoặc ba trùm không đủ chỗ xếp dọc, chuyển sang đường chéo và ghi lý do. Phiên chơi thử chỉ kết thúc khi người chơi thoát. Tách điều khiển tự động khỏi chế độ thủ công.

## V2.12F decisions (2026-12-22)

- Opt-in scenario schedule mode, integer 30 Hz logical ticks, monotonic battle-local IDs, deterministic priority/enqueue ordering and same-tick event insertion ordering. Missing source timing uses a synthetic profile, not source frame claims.
- Validate one supported operation before scheduling. Commit MP once at execution. Freeze the total damage roll and integer hit split on first impact, consume barrier per hit, and never redirect a defeated target's remaining impacts. Undo is allowed before sealing only. Refund after commitment is not supported. Stop/Sleep checks at commitment and opt-in hard interruption are supported.
- Keep `legacy` as the default. Scheduler smoke confirmed legacy AI fingerprints for all 700 pairs remain unchanged. No chain multiplier or undocumented effect plan is introduced.
- Stream historical snapshot manifests and retain compact summary dictionaries when updating the recovery index. Backup file authorization/classification is unchanged.
- Keep original hit frame metadata in its existing event field and store scheduler due time separately as a logical tick. A focused check guards this boundary. Synthetic automated evidence is not owner visual/audio acceptance. Production provider runtime remains blocked by the active manifest.

## V2.13A — separate presentation from combat

Keep the opcode registry intact. Use immutable offline presentation events, original stroke fixtures and closed authorization checks. Preserve source timing as evidence only. Defer runtime adapters, viewer playback and renderer pending owner review. See [schema](V2.13A_EFFECT_REGISTRY_SCHEMA.md) and [design](V2.13A_RENDERING_ARCHITECTURE.md).

## V2.13B · Original battle atlas

Generate a digest-pinned runtime subset from the presentation registry. Sample original pixel art on the logical scheduler clock and keep cue playback with BattleAudioDirector. Use a bounded sprite pool, baked particles and disposable synthetic capture stages. Preserve all source restrictions. Owner acceptance remains separate from regression results.

## V2.13C · Gauge and launch ownership

- Retain the existing unit, scheduler, dispatcher and authoritative per-recipient hit split. Explicit unit gauge and per-ability profiles opt in. The first positive ordinary impact per recipient earns gauge. Commitment spends once. Interruption after commitment gives no refund.
- Keep actor choice opt-in and preserve ordered actor UIDs in replay. Use explicit synthetic target shapes and separate single-operation support abilities.
- Use a scheduled launch, original pose strips, digest-checked Spark bindings and synthetic tones. Background emphasis is shared and bounded. No camera motion, source cinematic playback or Asset Viewer changes. Keep B and C subjective acceptance pending.
