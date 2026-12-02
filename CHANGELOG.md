# Nhật ký thay đổi — FFBE Remastered V2

**Dự án:** FFBE Remastered  
**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## [V2.00] — 2026-12-02

### Thêm
- Tạo tag backup `archive/v1-prototype` tại HEAD V1 (`f9f4ed5`).
- Tạo nhánh phát triển `rebuild/v2` từ HEAD V1.
- `docs/v2/PROJECT_CHARTER.md` — Dự án charter V2.
- `docs/v2/MASTER_ROADMAP.md` — Lộ trình chính V2 chi tiết.
- `docs/v2/OWNER_REQUIREMENTS.md` — Yêu cầu chủ sở hữu (Event, Gacha).
- `docs/v2/QUALITY_STANDARDS.md` — Tiêu chuẩn chất lượng V2.
- `docs/v2/SOURCE_ACQUISITION_PLAN.md` — Kế hoạch thu thập nguồn.
- `docs/v2/REFERENCE_PROJECT_POLICY.md` — Chính sách dự án tham khảo (Exvius Offline).
- `docs/v2/GIT_WORKFLOW.md` — Quy trình Git và tự động commit/push.
- `docs/v2/PROGRESS_TRACKER.md` — Theo dõi tiến độ V2.
- `docs/v2/DECISION_LOG.md` — Nhật ký quyết định V2.
- `ROADMAP.md` — Lộ trình phát triển gốc.
- `CHANGELOG.md` — Nhật ký thay đổi (tệp này).

### Thay đổi
- `AGENTS.md` — Thêm quy trình tự động commit và push được chủ sở hữu cho phép; cập nhật mốc đang hoạt động thành V2.00.
- `README.md` — Thêm phần thông tin V2 reboot và chiến lược Data-first Restoration.
- `PROJECT_PLAN.md` — Thêm phần thông tin V2 reboot.

### Lưu ý
- V1 được coi là Technical Prototype / Pre-Alpha; không được xóa hoặc viết lại trong V2.00.
- Không có nội dung gốc FFBE/Elvlin được nhập vào runtime trong V2.00.
- Quyền gate đánh dấu `not_passed`.
- Không commit kho lớn bên thứ ba, nhị phân gốc, hoặc tài nguyên bị bảo vệ vào Git công khai.
