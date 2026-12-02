# Nhật ký quyết định — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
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

## 3. Quyết định V2.01A

| # | Quyết định | Ngày | Người quyết định | Ghi chú |
|---|-----------|------|------------------|---------|
| D2.01A.01 | Xây dựng công cụ thu hoạch nguồn dưới `tools/acquisition/` | 2026-12-02 | Tác nhân Kilo | Manifest, registry, journal, duplicate, downloader, extractor, plan |
| D2.01A.02 | Cấu trúc lưu trữ `content-local/{sources,archives,raw,extracted,normalized,assets,staging,reports}` | 2026-12-02 | Tác nhân Kilo | Gitignored, ngoài Git công khai |
| D2.01A.03 | Elvlin revision 39 là nguồn đệ nhất (primary), manifest đã lưu tại `content-local/sources/elvlin/39/latest.json` | 2026-12-02 | Tác nhân Kilo | 32 packs, ~21.57 GB, vừa đủ ổ đĩa 90 GB |
| D2.01A.04 | lyrgard/ffbeEquip repository không tồn tại (HTTP 404) — không đăng ký | 2026-12-02 | Tác nhân Kilo | Dánh dấu là không có sản |
| D2.01A.05 | Quyền gate `not_passed` vẫn giữ — KHÔNG bulk download, KHÔNG nhập runtime | 2026-12-02 | Tác nhân Kilo | Chờ chủ sở hữu cấp entry phê duyệt |

## 4. Quyết định V1 (tham khảo, bảo lưu)

| # | Quyết định | Ngày | Nguồn |
|---|-----------|------|-------|
| D1.00 | Định danh composite `kind:REGION:native_id@form` | 2026-11-25 | P01 source audit |
| D1.01 | Quyền gate `not_passed` cho mọi giai đoạn V1 | 2026-11-25 | P01–P07 audit |
| D1.02 | Nội dung runtime là `SYNTHETIC_FIXTURE` / `REMASTERED_DESIGN` | 2026-11-25 | P01–P07 audit |
