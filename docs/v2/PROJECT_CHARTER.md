# Dự án Charter — FFBE Remastered V2

**Dự án:** FFBE Remastered  
**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Nhánh:** `rebuild/v2`  
**Checkpoint V1:** tag `archive/v1-prototype` (HEAD `f9f4ed5`)  
**Cơ sở dữ liệu:** Dữ liệu gốc FFBE Global và Nhật Bản  
**Nền tảng:** Windows và Linux (x86_64)  
**Trình chơi game:** Godot 4.x (GDScript)  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Tầm nhìn dự án

FFBE Remastered V2 là một dự án Game offline, độc lập, dành cho PC, xây dựng lại trải nghiệm RPG lượt chiến 2D của Final Fantasy Brave Exvius (FFBE) theo chiến lược **Data-first Restoration** (khôi phục dữ liệu trước tiên).

Dự án không phải là bản hồi sinh của dịch vụ gốc do nhà xuất bản vận hành. Dự án không giả định quyền truy cập vào mã nguồn server gốc, cơ sở hạ tầng sản xuất, tài khoản người chơi, hay quyền lợi trực tuyến. Dự án sẽ sử dụng kiến trúc game cục bộ mới, được tự triển khai.

## 2. Chiến lược phát triển V2

1. Thu thập tất cả dữ liệu và tài sản gốc FFBE có thể truy cập và được phép sử dụng.
2. Kiểm kho và xác thực nội dung đã thu thập.
3. Nghiên cứu cơ chế chơi game gốc FFBE.
4. Nghiên cứu Exvius Offline như tài liệu tham khảo kỹ thuật và chơi game chính (không phải kiến trúc mục tiêu).
5. Giữ nguyên yêu cầu thiết kế sự kiện (Event) và triệu hồi (Gacha) của chủ sở hữu.
6. Thiết kế Bản Thiết kế Trò chơi chi tiết (GDD).
7. Thiết kế kiến trúc mới dựa trên dữ liệu đã khôi phục thực tế.
8. Xây dựng lại chơi game theo từng bước tăng dần.
9. Xác thực chất lượng thông qua chơi game thực và thử nghiệm thủ công.

Không vội vàng phát triển.

## 3. Các nguyên tắc cốt lõi

- Dữ liệu trước (Data-first): nội dung gốc FFBE được ưu tiên trước việc xây dựng hệ thống mới.
- Giữ GL và JP tách biệt; không bao giờ hợp nhất tự động bằng ID số bản địa.
- Định danh nội dung conciencia khu vực: `kind:REGION:native_id@form`.
- Nội dung gốc và nội dung mới được viết lại phải dễ phân biệt.
- Không tạo hoặc giả dữ liệu bị thiếu.
- Không bỏ qua DRM, xác thực, hay quyền truy cập.
- Không redistribute tài nguyên bản quyền không có phép.
- Giữ bản sao nguồn gốc bất biến; lưu kho lớn bên ngoài Git công khai.
- Quyền phân phối (rights gate) đánh dấu `not_passed` cho đến khi có phép hợp lệ.

## 4. Phạm vi V2.00 (mốc hiện tại)

V2.00 chỉ bao gồm:
- Khôi phục an toàn V1 dưới dạng checkpoint `archive/v1-prototype`.
- Tạo nhánh phát triển `rebuild/v2`.
- Thiết lập tài liệu dự án, lộ trình chính, quy trình Git, tiêu chuẩn chất lượng.
- Chuẩn bị kế hoạch thu thập dữ liệu cho V2.01.

V2.00 **không** bao gồm:
- Tải lớn dữ liệu hoặc tài sản gốc FFBE.
- Nhập nội dung gốc vào runtime.
- Thay đổi hoặc xóa mã V1 đã có.

## 5. Mốc V2 (tóm tắt)

| Mốc | Tên | Mục tiêu chính |
|-----|-----|----------------|
| V2.00 | Project Reboot and Git Workflow | Khôi phục V1, tạo nhánh, tài liệu, chuẩn bị thu thập |
| V2.01 | Full Original Data Acquisition | Thu thập dữ liệu gốc được phép |
| V2.02 | Raw Data and Asset Inventory | Kiểm kho dữ liệu thô và tài sản |
| V2.03 | Exvius Offline Research | Nghiên cứu dự án tham khảo |
| V2.04 | Original FFBE Mechanics Research | Nghiên cứu cơ chế gốc |
| V2.05 | Game Design Document | Thiết kế GDD |
| V2.06 | Data Architecture | Kiến trúc dữ liệu |
| V2.07 | Data Normalization and Validation | Chuẩn hóa và xác thực dữ liệu |
| V2.08 | Asset Processing and Reconstruction | Xử lý và tái cấu trúc tài sản |
| V2.09 | Godot Architecture | Kiến trúc Godot |
| V2.10–V2.29 | Hệ thống chơi game, UI, QA, phát hành | Xem MASTER_ROADMAP.md |

## 6. Liên quan

- `README.md` — tổng quan dự án, tầm nhìn, nền tảng, phạm vi.
- `PROJECT_PLAN.md` — bảnレン contract, định nghĩa sản phẩm, giai đoạn giao hàng.
- `FEATURE_MASTER_LIST.md` — danh sách tồn vong tính năng, hợp đồng theo dõi.
- `docs/v2/MASTER_ROADMAP.md` — lộ trình chính V2 chi tiết.
- `docs/v2/OWNER_REQUIREMENTS.md` — yêu cầu chủ sở hữu (Event, Gacha).
- `docs/v2/QUALITY_STANDARDS.md` — tiêu chuẩn chất lượng.
- `docs/v2/SOURCE_ACQUISITION_PLAN.md` — kế hoạch thu thập nguồn.
- `docs/v2/REFERENCE_PROJECT_POLICY.md` — chính sách dự án tham khảo (Exvius Offline).
- `docs/v2/GIT_WORKFLOW.md` — quy trình Git.
- `docs/v2/PROGRESS_TRACKER.md` — theo dõi tiến độ.
- `docs/v2/DECISION_LOG.md` — nhật ký quyết định.
