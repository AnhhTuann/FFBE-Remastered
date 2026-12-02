# Lộ trình phát triển đã cập nhật — FFBE Remastered

**Ngày:** 2026-12-02  
**Nhánh hiện tại:** `phase-6-event-center-collaboration` (P07 hoàn thành)  
**Công cụ Godot:** 4.7.2-stable  
**Cổng quyền:** `not_passed`  
**Ngôn ngữ báo cáo:** Tiếng Việt (các thuật ngữ kỹ thuật bằng tiếng Anh giữ nguyên)

---

## 1. Tổng quan lộ trình

Lộ trình này chỉnh sửa lại danh sách tính năng hiện có (`FEATURE_MASTER_LIST.md`) dựa trên kết quả kiểm tra thực tế từ P01–P07. Các giai đoạn P08–P12 chưa được bắt đầu và chờ chủ sở hữu phê duyệt điểm mốc P07 trước khi triển khai.

Không bắt đầu bất kỳ giai đoạn mới nào mà không có hướng dẫn rõ ràng từ chủ sở hữu. Tất cả nội dung runtime trong các giai đoạn tiếp theo phải là `SYNTHETIC_FIXTURE` hoặc `REMASTERED_DESIGN` cho đến khi cổng quyền được chuyển sang trạng thái khác.

---

## 2. Tình trạng các giai đoạn đã hoàn thành (P01–P07)

| Giai đoạn | Tên | Nhánh | Trạng thái | Tiep tuc duoc du bao |
|---------|-----|-------|-----------|---------------------|
| P01 | Kiểm tra dữ liệu và tài nguyên toàn diện | `phase-0-source-audit` | Hoàn thành | Không; dữ liệu P01 đã khóa |
| P02 | Godot Foundation và Character Viewer | `phase-1-godot-foundation` | Hoàn thành (14/15) | Xuất bản thực thi bị chặn do thiếu mẫu xuất |
| P03 | Battle Engine (chiến đấu trực tiếp) | `phase-2-battle-engine` | Hoàn thành | Không |
| P04 | Tiến trình nhân vật, trang bị, NV/NV+, TMR/STMR | `phase-3-character-progression` | Hoàn thành | Không |
| P04.6 | Cứng chốt nền tảng P03 | `phase-3-hardening` | Hoàn thành | Không |
| P05 | Esper, Summon, kinh tế mô phỏng | `phase-4-esper-summon-economy` | Hoàn thành | Không |
| P06 | Thế giới, khám phá, câu chuyện, nhiệm vụ | `phase-5-world-exploration-story` | Hoàn thành | Không |
| P06.1 | Cứng chốt lưu và settlement thế giới | `phase-5-world-exploration-story` | Hoàn thành | Không |
| P06.1.1 | Guard khởi động lại trận khi pending | `phase-5-world-exploration-story` | Hoàn thành | Không |
| P07 | Event Center (sự kiện ngoại tuyến) | `phase-6-event-center-collaboration` | Hoàn thành | Không |

---

## 3. Các giai đoạn kế hoạch (P08–P12)

### P08 — Endgame và thử thách (EN01–EN09)

**Tập trung:** Nội dung cuối時代, thử thách điểm số, phòng thử, bản ghi cá nhân.

| ID | Tính năng | Mốc đề xuất | Trạng thái | Lưu ý |
|----|-----------|-------------|-----------|-------|
| EN01 | Dark Visions / thử thách điểm số | P08 | Chưa bắt đầu | Xác thực nhiệm vụ đủ điều kiện, đầu vào điểm số, ngưỡng |
| EN02 | Clash of Wills và cơ chế morale | P08 | Chưa bắt đầu | Độ khó, morale, điều chỉnh và kiểm tra điểm số |
| EN03 | World of Visions | P08 | Chưa bắt đầu | Định nghĩa gặp gỡ và điểm số theo sự kiện |
| EN04 | phòng thử rơi, phẫn nộ, thù chuồng, tái sinh | P08 | Chưa bắt đầu | Kiểm tra tên và sự dụng chắc chắn; có thể chơi lại |
| EN05 | phòng thử vũ khí / trận đấu hoán đổi 10 đơn vị | P08 | Chưa bắt đầu | Hạn chế hoán đổi và trạng thái chiến đấu dùng chung |
| EN06 | Series Boss Battle, Chronicle Battle | P08 | Chưa bắt đầu | Thương hiệu/danh mục thưởng và tiến trình |
| EN07 | Twelve Types Takedown, Sealed Tower và thử thách khu vực khác | P08 | Chưa bắt đầu | Kiểm tra khu vực/era trước khi khẳng định triển khai |
| EN08 | Dummy huấn luyện / chế độ thực hành | P08/P09 | Chưa bắt đầu | Thử nghiệmdamage và chuỗi liên kết có thể tái tạo |
| EN09 | Điểm số cá nhân, bản ghi và phần thưởng ngoại tuyến | P08 | Chưa bắt đầu | Điểm số cục bộ, không bịa xếp hạng trực tuyến |

**Cổng vào P08:** Phê duyệt P07 từ chủ sở hữu; cổng quyền vẫn `not_passed`; nội dung phải là dự án viết lại.

### P09 — Hệ thống phụ (AX01–AX12)

**Tập trung:** Hệ thống hỗ trợ, trường hợp sử dụng ngoại tuyến, không phụ thuộc máy chủ.

| ID | Tính năng | Mốc đề xuất | Trạng thái | Lưu ý |
|----|-----------|-------------|-----------|-------|
| AX01 | Sân khấu (Arena) | P09 | Chưa bắt đầu | Đối thủ AI ngoại tuyến; gắn nhãn là bản chỉnh sửa rõ ràng |
| AX02 | Colosseum | P09 | Chưa bắt đầu | Vòng PvE và tiến trình |
| AX03 | Đơn vị bạn bè / Đồng đội | P09 | Chưa bắt đầu | Danh sách địa phương hoặc đồng đội đồng ý mô phỏng; không phụ thuộc trực tuyến |
| AX04 | Đěr tùy (Expedition) | P09 | Chưa bắt đầu | Sự dụng theo khu vực, cử động, trở về, thành công/phần thưởng |
| AX05 | Phòng spielen mảnh vỡ và phòng làm nông tài nguyên | P09 | Chưa bắt đầu | Luồng tài nguyên có thể chơi lại và kiểm tra hạn chế lịch sử |
| AX06 | Hạng người chơi, năng lượng/sức thấu, mở khóa | P09 | Chưa bắt đầu | Tiến trình và lưu trữ tài nguyên địa phương |
| AX07 | Nhiệm vụ hằng ngày/ chung, bảng tân thủ, thành tựu | P09 | Chưa bắt đầu | Theo dõi hoàn thành cục bộ và yêu cầu phần thưởng |
| AX08 | Hộp thư, lịch sử phần thưởng/quà tặng, phần thưởng đăng nhập | P09 | Chưa bắt đầu | Giao hàng ngoại tuyến; không phụ thuộc đồng hồ máy chủ |
| AX09 | Quản lý đội và bộ tải theo chế độ | P04/P09 | Chưa bắt đầu | Lưu trữ bộ cài đặt trước và xác thực |
| AX10 | Cửa hàng, menu hoán đổi, chế tạo và mua sắm vật phẩm | P05/P09 | Chưa bắt đầu | Không thanh toán bên ngoài, giao dịch nguyên tử |
| AX11 | Thông báo, trợ giúp, hướng dẫn, sách tham khảo và kho lưu trữ cập nhật lịch sử | P09/P10 | Chưa bắt đầu | Tra cứu cục bộ và nguồn gốc |
| AX12 | Thêm chế độ lịch sử và hệ thống tiến trình | P10 | Chưa bắt đầu | Kiểm tra khoảng trống với sự chắc chắn rõ ràng |

**Cổng vào P09:** Hoàn thành P08; cổng quyền vẫn `not_passed`.

### P10 — Mở rộng kiểm tra nội dung khu vực và nhập khẩu được kiểm soát

**Tập trung:** Mở rộng kiểm tra GL/JP theo danh mục và era, nhập khẩu được kiểm soát qua sổ phê duyệt nhập khẩu.

| Công việc | Chi tiết | Trạng thái |
|----------|---------|-----------|
| Kiểm tra mở rộng GL/JP | Kiểm tra đơn vị, kỹ năng, trang bị, sự kiện theo khu vực và era | Chưa bắt đầu |
| Nhập khẩu được kiểm soát | Dùng `data/import-approvals/registry.json`; fail-closed; không tự cấp phép | Chưa bắt đầu |
| Đánh giá va chạm ID | Xử lý 5,181 ứng viên va chạm, 11 xung đột đơn vị GL/JP | Chưa bắt đầu |
| Bản đồ tham chiếu chưa giải quyết | Xử lý 651 tham chiếu P0 (đã phân loại: 0 chưa giải quyết sau kiểm tra theo loại) | Đã phân loại |

**Cổng vào P10:** Cổng quyền phải được xem xét lại bởi con người; không nhập khẩu nội dung gốc cho đến khi có giấy phép.

### P11 — Gói nội dung, hỗ trợ mod, địa phương hóa

**Tập trung:** Kiến trúc gói nội dung phiên bản, hỗ trợ mod, mở rộng địa phương hóa.

| Công việc | Chi tiết | Trạng thái |
|----------|---------|-----------|
| Gói nội dung phiên bản | Mỗi gói có manifest: pack ID, namespace, vùng, phiên bản nguồn, phiên bản schema, phụ thuộc, băm, bằng chứng, metadata quyền | Chưa bắt đầu |
| Hỗ trợ mod | Tải gói an toàn, không plugin thực thi theo mặc định | Chưa bắt đầu |
| Mở rộng địa phương hóa | Thêm ngôn ngữ, phông chữ, kiểm tra tràn văn bản | Chưa bắt đầu |
| New Game+ và chế độ cát cát | Semantics lưu riêng, xem xét thiết kế rõ ràng | Chưa bắt đầu |

**Cổng vào P11:** Cổng nhập khẩu phải được cứng chốt (không chấp nhận tự khai báo `cleared_for_specified_use` mà không có sổ phê duyệt độc lập).

### P12 — Kiểm thử toàn diện, tối ưu hóa và phát hành Windows/Linux

**Tập trung:** Chuẩn bị bản phát hành, chạy thử thực tế, tài liệu, giấy phép.

| Công việc | Chi tiết | Trạng thái |
|----------|---------|-----------|
| Cài đặt mẫu xuất Godot 4.7.2.stable | Tải mẫu chính thức, xác thực SHA-256/SHA-512, đặt vào `~/.local/share/godot/export_templates/4.7.2.stable/` | Chưa bắt đầu (chặn hiện tại) |
| Tạo bản thực thi Linux và Windows | `--export-release` cho cả hai preset | Chặn do thiếu mẫu |
| Chạy thử Linux thực tế | `--headless --quit-after 300` trên bản xuất Linux | Chưa bắt đầu |
| Chạy thử Windows thực tế | Cần máy chủ Windows; không thể chạy trên máy chủ Linux hiện tại | Chặn |
| Benchmark hiệu quả | Khởi động, tải, bộ nhớ, khung hình giây; không khẳng định FPS không được hỗ trợ | Chưa bắt đầu |
| Tài liệu phát hành | Giới thiệu cobertura GL/JP, bản ghi chưa xác thực, cơ chế đã triển khai vs đã chỉnh sửa, sự dụng sự kiện lịch sử, ngôn ngữ/nền tảng được hỗ trợ, lỗi đã biết, trạng thái quyền | Chưa bắt đầu |

**Cổng vào P12:** Tất cả giai đoạn trước hoàn thành; mẫu xuất đã cài đặt; cổng quyền được xem xét lại.

---

## 4. Các chặn trở ngại và giải pháp

| Chặn | Mức độ | Giải pháp |
|------|--------|-----------|
| Miếu xuất Godot 4.7.2.stable thiếu | Cao | Tải `Godot_v4.7.2-stable_export_templates.tpz` chính thức, xác thực băm, đặt vào thư mục mẫu cục bộ, không cài đặt làm root trừ khi được chap nhận rõ ràng. |
| Không thể chạy thử Windows | Trung bình | Yêu cầu chủ sở hữu chạy bản thực thi Windows trên phần cứng Windows; xuất thành công không phải bằng chứng chạy thử. |
| Cổng quyền `not_passed` | Cao | Không nhập khẩu nội dung gốc FFBE/Elvlin; không phân phối công khai; chỉ nội dung dự án viết lại. |
| Phê duyệt trực quan chưa xác thực | Trung bình | Chủ sở hữu kiểm tra ảnh chụp màn hình giữ trong `docs/qa/screenshots/`; tự động hóa chỉ xác nhận hình học và không có lỗi runtime. |
| Khôi phục pending chỉ trong bộ nhớ | Trung bình | Không khẳng định khả năng chống quá trình kết thúc bất thường; nếu cần, xét thêm tính bất biến lưu trên ổ cứng trong P10/P12. |

---

## 5. Các tiêu chí chốt giai đoạn (Definition of Done) chung

Mọi giai đoạn P08–P12 phải đáp ứng:

1. Nhánh được tạo từ commit đã xác thực của giai đoạn trước, không từ `main`.
2. Không đẩy, hợp nhất mạnh, đặt lại cứng, `git clean`, hoặc thay đổi `main`.
3. Nội dung runtime chỉ là `SYNTHETIC_FIXTURE` hoặc `REMASTERED_DESIGN` cho đến khi cổng quyền được chuyển đổi.
4. Kiểm thử Godot toàn bộ thoát mã 0, không có `SCRIPT_ERROR` hoặc `Parse Error`.
5. Kiểm tra tiêu cực (`FFBE_TEST_NEGATIVE_CONTROL=1`) thoát mã 1 như thiết kế.
6. Kiểm tra Python toàn bộ thoát mã 0.
7. Báo cáo địa phương hóa: `status: pass`, không có khóa bị thiếu, không có sự không khớp dấu giữ chỗ.
8. Chụp ảnh trực quan thực với số dòng lỗi runtime bằng 0; không sử dụng ảnh mô phỏng.
9. Kiểm tra `git diff --check` thoát mã 0.
10. Cổng nhập khẩu fail-closed; sổ phê duyệt độc lập với gói nhập vào.

---

## 6. Lời khuyên tiếp theo

1. Chờ chủ sở hữu xem xét báo cáo kiểm toán cuối cùng (`docs/qa/final-audit-report.md`).
2. Nếu được phê duyệt, tạo nhánh P08 từ commit hiện tại của `phase-6-event-center-collaboration`.
3. Không bắt đầu P08 mà không có chỉ thị rõ ràng từ chủ sở hữu.
4. Cập nhật `FEATURE_MASTER_LIST.md` và `AGENTS.md` khi có bằng chứng mới.

---

## 7. Liên quan

- `README.md` — định danh dự án, tầm nhìn, nền tảng, phạm vi.
- `PROJECT_PLAN.md\) — bảnレン contract, định nghĩa sản phẩm, giai đoạn giao hàng.
- `FEATURE_MASTER_LIST.md\) — danh sách tồn vong tính năng, hợp đồng theo dõi.
- `AGENTS.md\) — hướng dẫn tác nhân, ánh xạ kỹ năng, quy trình kiểm tra điểm mốc.
- `docs/audit/audit-report.md\) — báo cáo kiểm tra dữ liệu P0.
- `docs/audit/safe-import-plan.md\) — kế hoạch nhập khẩu an toàn.
- `docs/architecture/importer-security.md\) — kiến trúc cổng nhập khẩu.
- `docs/qa/prompt07-final-report.md\) — báo cáo cuối P07.
- `docs/qa/phase3-hardening-report.md\) — báo cáo cứng chốt P04.6.
- `docs/data-dictionary/event-schema.md\) — hợp đồng bản ghi sự kiện.
- `docs/data-dictionary/world-story-schema.md\) — hợp đồng bản ghi thế giới/câu chuyện.
- `docs/game-design/combat-mechanics-research.md\) — nghiên cứu cơ chế chiến đấu.
