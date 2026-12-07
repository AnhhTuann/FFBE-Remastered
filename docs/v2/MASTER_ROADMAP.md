# Lộ trình chính — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Nhánh:** `rebuild/v2`  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Tổng quan

Lộ trình này thay thế lộ trình P01–P12 của V1 bằng chiến lược **Data-first Restoration**. Mỗi mốc V2 có mục tiêu, phụ thuộc, sản phẩm giao, rủi ro, tiêu chí chốt và cổng thoát rõ ràng. Các mốc lớn được chia thành các batch nhỏ, độc lập kiểm thử.

Không đánh dấu mốc chưa triển khai hoặc chưa xác thực là đã hoàn thành.

---

## 2. Các mốc V2

### V2.00 — Project Reboot and Git Workflow

**Mục tiêu:** Khôi phục an toàn V1, tạo nhánh phát triển, thiết lập tài liệu và quy trình Git.

**Phụ thuộc:** V1 tại `archive/v1-prototype` (HEAD `f9f4ed5`).

**Sản phẩm giao:**
- Tag `archive/v1-prototype` tại HEAD V1.
- Nhánh `rebuild/v2`.
- `docs/v2/PROJECT_CHARTER.md`, `MASTER_ROADMAP.md`, `OWNER_REQUIREMENTS.md`, `QUALITY_STANDARDS.md`, `SOURCE_ACQUISITION_PLAN.md`, `REFERENCE_PROJECT_POLICY.md`, `GIT_WORKFLOW.md`, `PROGRESS_TRACKER.md`, `DECISION_LOG.md`.
- Cập nhật `AGENTS.md`, `README.md`, `PROJECT_PLAN.md`.
- Tạo `ROADMAP.md`, `CHANGELOG.md`.

**Rủi ro:** Thay đổi nhánh làm thất quy trình V1 hiện có.

**Tiêu chí chốt:**
- V1 được khôi phục an toàn dưới dạng tag.
- Nhánh `rebuild/v2` tồn tại và được đẩy lên remote.
- Tài liệu V2 có nội dung cụ thể, không phải mẫu chung.
- Không có tài nguyên gốc FFBE bị giới hạn được commit vào Git công khai.

**Cổng thoát:** Chủ sở hữu xem xét và chấp nhận tài liệu V2.00.

---

### V2.01 — Full Original Data Acquisition

**Mục tiêu:** Thu thập tất cả dữ liệu và tài sản gốc FFBE có thể truy cập và được phép sử dụng từ các nguồn được xác định.

**Phụ thuộc:** V2.00 hoàn thành; quyền phân phối được xem xét lại.

**Sản phẩm giao:**
- Bản sao nguồn gốc (immutable) lưu ngoài Git công khai.
- Manifest nguồn gắn phiên bản, checksum SHA-256, vùng, danh mục.
- Báo cáo kiểm kho nguồn.

**Rủi ro:** Dung lượng kho lớn (ví dụ DaddyRaegen/ffbe_asset_dump ~3.6 GB); không có giấy phép phân phối rõ ràng.

**Tiêu chí chốt:** Tất cả nguồn ứng viên đã được xác minh tính sẵn sàng; không tải lớn trước khi kiểm tra dung lượng.

**Cổng thoát:** Bản sao nguồn được bảo lưu bất biến; báo cáo quyền và giấy phép hoàn chỉnh.

**Trạng thái (2026-12-03, V2.01F):** 5/5 provider đã xác minh toàn vẹn trên persistent storage (Elvlin 32 archives + extraction, aEnigmatic GL/JP, DanUgore, DaddyRaegen 148,131 Git tree entries + SHA-256 inventory đầy đủ); asset relationships validated; backup metadata phục hồi được và xác minh độc lập. Chi tiết: `docs/v2/V2.01_ACQUISITION_EXIT_REPORT.md`. Runtime/redistribution gates vẫn BLOCKED độc lập.

---

### V2.02 — Raw Data and Asset Inventory

**Mục tiêu:** Kiểm kho dữ liệu thô và tài sản đã thu thập; phân loại theo vùng và danh mục.

**Phụ thuộc:** V2.01 hoàn thành.

**Sản phẩm giao:**
- Báo cáo kiểm kho dữ liệu thô (GL, JP).
- Báo cáo kiểm kho tài sản (sprite, animation, nền, UI, âm thanh).
- Báo cáo sai sót tham chiếu và va chạm ID khu vực.

**Rủi ro:** Dữ liệu thô không đầy đủ hoặc không đồng nhất giữa GL và JP.

**Tiêu chí chốt:** Mọi nguồn được gắn nhãn `RECOVERED`, `PARTIAL`, `UNVERIFIED`, hoặc `UNAVAILABLE`; không có bản ghi nào được đánh dấu `VERIFIED` trừ khi có bằng chứng độc lập.

**Cổng thoát:** Báo cáo kiểm kho được chủ sở hữu xem xét.

**Trạng thái (2026-12-03, V2.02):** Unified SQLite inventory index tại `content-local/inventory/inventory.db` (166,346 files / 94 datasets / 591 ndjson instances / 367 unique tables / 14 evidence rows); integrity gaps của `verify_sources.py` đã đóng; searchable CLI + tests. Chi tiết: `docs/v2/V2.02_RAW_DATA_INVENTORY.md`, `V2.02_ASSET_INVENTORY.md`, `V2.02_COVERAGE_AND_GAPS.md`.

---

### V2.03 — Exvius Offline Research

**Mục tiêu:** Nghiên cứu kiến trúc, hành vi chơi game, manifest nội dung, thích ứng ngoại tuyến và quyết định khôi phục của Exvius Offline làm tài liệu tham khảo chính.

**Phụ thuộc:** V2.02 hoàn thành.

**Trạng thái (2026-12-04, V2.03):** Research hoàn tất trên pinned reference v0.1.93@`34d9971` — architecture (patched client + embedded Python engine), offline adaptations, battle/progression/gacha/event/story/save systems, content manifest & overlay precedence, evidence registry 61 claims (43 SOURCE_CONFIRMED / 8 DATA_SUPPORTED / 5 DOCUMENTED / 1 HYPOTHESIS / 4 UNVERIFIED). 12 reports + adaptation matrix tại `docs/v2/research/exvius-offline/`. Không implementation, không asset import.

**Sản phẩm giao:**
- Báo cáo nghiên cứu Exvius Offline (khiến trúc, cơ chế, manifest).
- Bảng ánh xạ giữa thiết kế Exvius Offline và yêu cầu chủ sở hữu FFBE Remastered.

**Rủi ro:** Exvius Offline là tham khảo, không phải kiến trúc mục tiêu; không sao chép mã hoặc tài sản mà không có phép.

**Tiêu chí chốt:** Phân biệt rõ giữa tham khảo và thiết kế tự triển khai.

**Cổng thoát:** Báo cáo nghiên cứu hoàn chỉnh; không có mã Exvius Offline được sao chép vào repo công khai.

---

### V2.04 — Original FFBE Mechanics Research

**Mục tiêu:** Nghiên cứu cơ chế chơi game gốc FFBE (chiến đấu, tiến trình, triệu hồi, sự kiện, v.v.) từ các nguồn được phép.

**Phụ thuộc:** V2.03 hoàn thành.

**Sản phẩm giao:**
- Báo cáo nghiên cứu cơ chế gốc FFBE (GL và JP).
- Danh sách cơ chế đã xác thực, chưa xác thực, và không có sẵn.

**Rủi ro:** Cơ chế gốc không được công khai đầy đủ; dữ liệu fan project được sửa đổi (COMMUNITY_MODIFIED).

**Tiêu chí chốt:** Mọi cơ chế được gắn nhãn `ORIGINAL_RULE`, `REMASTERED_ADAPTATION`, hoặc `CUSTOM_EXTENSION`.

**Cổng thoát:** Báo cáo cơ chế gốc được chủ sở hữu xem xét.

---

### V2.05 — Game Design Document

**Mục tiêu:** Thiết kế Bản Thiết kế Trò chơi chi tiết dựa trên dữ liệu đã khôi phục.

**Phụ thuộc:** V2.04 hoàn thành.

**Sản phẩm giao:**
- `docs/game-design/GDD.md` (hoặc tương đương).
- Tách biệt yêu cầu chủ sở hữu đã xác nhận và quyết định kỹ thuật được đề xuất.

**Rủi ro:** Thiết kế quá sớm trước khi dữ liệu gốc đủ.

**Tiêu chí chốt:** GDD ghi rõ nguồn bằng chứng cho từng yêu cầu.

**Cổng thoát:** GDD được chủ sở hữu phê duyệt.

---

### V2.06 — Data Architecture

**Mục tiêu:** Thiết kế kiến trúc dữ liệu mới xung quanh dữ liệu đã khôi phục thực tế.

**Phụ thuộc:** V2.05 hoàn thành.

**Sản phẩm giao:**
- Bản thiết kế kiến trúc dữ liệu (schema, định danh, mapping vùng).
- Quy trình chuẩn hóa và xác thực thiếu tham chiếu.

**Rủi ro:** Thiết kế không khớp với dữ liệu gốc thực tế.

**Tiêu chí chốt:** Kiến trúc hỗ trợ định danh `kind:REGION:native_id@form`.

**Cổng thoát:** Bản thiết kế được xem xét kỹ thuật.

---

### V2.07 — Data Normalization and Validation

**Mục tiêu:** Chuẩn hóa và xác thực dữ liệu đã thu thập; tạo báo cáo thiếu tham chiếu và va chạm ID.

**Phụ thuộc:** V2.06 hoàn thành.

**Sản phẩm giao:**
- Dữ liệu chuẩn hóa lưu ngoài Git công khai.
- Báo cáo chuẩn hóa, thiếu tham chiếu, va chạm ID GL/JP.

**Rủi ro:** Dữ liệu gốc thiếu trường hoặc không đồng nhất.

**Tiêu chí chôt:** Không có bản ghi nào được đánh dấu `VERIFIED` trừ khi có bằng chứng độc lập.

**Cổng thoát:** Báo cáo chuẩn hóa hoàn chỉnh.

---

### V2.08 — Asset Processing and Reconstruction

**Mục tiêu:** Xử lý và tái cấu trúc tài sản (sprite, animation, nền, UI) sang định dạng Godot, giữ chất lượng pixel-art gốc.

**Phụ thuộc:** V2.07 hoàn thành.

**Sản phẩm giao:**
- Tài sản được xử lý lưu ngoài Git công khai.
- Công cụ xem trước nhân vật và tài sản (tái dùng `game/scenes/viewer/`).

**Rủi ro:** Kích thước kho lớn; tài sản bị giới hạn không được đưa vào Git công khai.

**Tiêu chí chốt:** Tài sản được gắn nhãn quyền và nguồn gốc.

**Cổng thoát:** Báo cáo xử lý tài sản hoàn chỉnh.

---

### V2.09 — Godot Architecture

**Mục tiêu:** Thiết kế kiến trúc Godot mới (scenes, scripts, autoload, repositories).

**Phụ thuộc:** V2.08 hoàn thành.

**Sản phẩm giao:**
- Bản thiết kế kiến trúc Godot.
- Các scene và scriptkeleton chưa có nội dung gốc giới hạn.

**Rủi ro:** Kiến trúc không hỗ trợ dữ liệu gốc thực tế.

**Tiêu chí chốt:** Kiến trúc độc lập, không sao chép Exvius Offline.

**Cổng thoát:** Bản thiết kế được xem xét kỹ thuật.

---

### V2.13 — Battle Effects, Limit Burst & CG Cinematic System (đề xuất mở rộng, V2.11.1d §13)

**Trạng thái:** ĐỀ XUẤT roadmap — chưa phê duyệt, chưa triển khai. Các phân mốc dưới đây là đề xuất chia nhỏ, không phải cam kết lịch.

**Bối cảnh:** V2.11.1d xác nhận nhiều nhân vật FFBE gốc dùng **CGI movie dựng sẵn** khi kích hoạt Limit Burst (xem `docs/game-design/CG_LIMIT_BURST_SYSTEM.md` — 118 CPK `LBMovie*` chứa USM/WAV, 112 unit id, 111 khớp manifest). Pipeline sprite hiện tại không khôi phục cinematic; cần milestone riêng sau Battle Engine.

**Phân mốc đề xuất:**

- **V2.13A — Battle Effect Source Inventory:** kiểm kê effect/battle-asset sources hiện có (sprites, shaders, particles, sound references) từ datasets đã acquire; phân loại confirmed/container/metadata-only/unavailable.
- **V2.13B — Effect Reconstruction and Rendering:** tái cấu trúc effect sprites theo pipeline CGG/CGS mở rộng hoặc format riêng; render trong battle scene.
- **V2.13C — Sprite-based Limit Burst Presentation:** trình bày LB dạng sprite (`limit_atk`/`limit_move` đã reconstruct) như presentation layer trên battle state machine.
- **V2.13D — Cinematic Container Research and Inventory:** decode CPK TOC/USM (CRI/Scaleform `CRID`)/ACB semantics; inventory đầy đủ cinematic, audio refs, regional variants; xác định gaps acquisition.
- **V2.13E — Authorized Cinematic Reconstruction and Mapping:** extraction/transcode được phép, mapping cinematic↔unit/form/region bằng bằng chứng; provenance đầy đủ.
- **V2.13F — Cinematic Playback and Audio Synchronization:** USM playback (native decode hoặc transcode offline), voice/music sync, skip, settings disable, Windows+Linux, offline.
- **V2.13G — Cinematic Asset Viewer Integration:** preview cinematic trong Asset Viewer (thumbnail/play/skip), status riêng không trộn sprite anims.
- **V2.13H — Battle Effects and Cinematic Integration QA:** exactly-once damage/effect semantics, fallback sprite khi cinematic thiếu, regression toàn hệ thống.

**Yêu cầu Audio System tương lai (bao trùm trong V2.13+):** sound effects, battle music, background music, character voices, Limit Burst cinematic audio; nghiên cứu audio container (ACB/ADX/WAV), đồng bộ hóa, volume/mute controls.

**Ràng buộc:** cinematic là presentation asset, không phải authoritative battle mechanics; mọi extraction/transcode giữ local + provenance; không bypass DRM/encryption; quyết định thiết kế mở trong CG_LIMIT_BURST_SYSTEM.md §5 chờ owner.

---

### V2.10–V2.29 (tóm tắt)

Các mốc sau được liệt kê trong `docs/v2/MASTER_ROADMAP.md` chi tiết. Mỗi mốc sẽ được triển khai sau khi mốc trước hoàn thành và được chủ sở hữu phê duyệt.

---

## 3. Cổng thoát chung (áp dụng mọi mốc V2)

1. Nhánh được tạo từ commit đã xác thực của mốc trước, không từ `main`.
2. Không đẩy, hợp nhất mạnh, đặt lại cứng, `git clean`, hoặc thay đổi `main`.
3. Nội dung runtime chỉ là `SYNTHETIC_FIXTURE` hoặc `REMASTERED_DESIGN` cho đến khi cổng quyền được chuyển đổi.
4. Không có tài nguyên gốc FFBE bị giới hạn trong commit/push công khai.
5. Tài liệu mốc được cập nhật (`PROGRESS_TRACKER.md`, `DECISION_LOG.md`).
6. Chủ sở hữu phê duyệt trước khi bắt đầu mốc tiếp theo.
