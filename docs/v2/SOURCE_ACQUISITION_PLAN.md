# Kế hoạch thu thập nguồn — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Mục tiêu

Chuẩn bị kế hoạch thu thập dữ liệu và tài sản gốc FFBE cho V2.01 (Full Original Data Acquisition). Không bắt đầu tải lớn hoặc nhập nội dung gốc vào runtime trong V2.00.

---

## 2. Các nguồn ứng viên

| # | Nguồn | Khu vực | Loại nội dung | Trạng thái truy cập | Giấy phép | Quyền phân phối |
|---|-------|---------|---------------|-------------------|-----------|-----------------|
| 1 | Elvlin/exvius-offline | GL | Metadata khách hàng ngoại tuyến, sự kiện, banner, trang bị, gói dữ liệu | Có (Git tree/raw) | Không có LICENSE | Không có quyền phân phối rõ ràng |
| 2 | DaddyRaegen/ffbe_asset_dump | GL + JP + shared | Tài sản trực quan, catalog, animation CSV, frame metadata | Có (Git tree API) | Không có LICENSE | Không có quyền phân phối rõ ràng |
| 3 | DanUgore/ffbe_data | GL + JP | JSON dữ liệu cấu trúc (snapshot 2018) | Có (full clone) | Không có LICENSE | Không có quyền phân phối rõ ràng |
| 4 | aEnigmatic/ffbe | GL | JSON dữ liệu cắm trộm (32 file) | Có (GitHub web) | MIT (mã nguồn) | Không bỏ quyền dữ liệu trò chơi |
| 5 | aEnigmatic/ffbe-jp | JP | JSON dữ liệu cắm trộm (30 file) | Có (GitHub web) | MIT (mã nguồn) | Không bỏ quyền dữ liệu trò chơi |
| 6 | lyrgard/ffbeEquip | GL | Công cụ web lọc trang bị | Không (repository không tồn tại) | ISC (mã nguồn) | Không phải nguồn dữ liệu thô |

---

## 3. Ưu tiên thu thập

| Ưu tiên | Nguồn | Lý do |
|---------|-------|-------|
| 1 | Elvlin/exvius-offline | Primary gameplay and technical reference; dữ liệu gói (packs) có thể được giữ nguyên khi được phép; manifest `data/latest.json` liệt kê các pack với URL, SHA-256, kích thước |
| 2 | DaddyRaegen/ffbe_asset_dump | Tài sản trực quan (sprite, animation CSV, frame metadata) — nhưng ~3.6 GB, cần kiểm tra dung lượng trước khi tải |
| 3 | aEnigmatic/ffbe (GL) | JSON cấu trúc đầy đủ, 32 file, các danh mục quan trọng (units, skills, equipment, materia, limitbursts, summon, monster_ai, missions) |
| 4 | aEnigmatic/ffbe-jp (JP) | Tương đương GL cho vùng JP |
| 5 | DanUgore/ffbe_data | Dữ liệu 2018, snapshot lịch sử |
| 6 | lyrgard/ffbeEquip | Công cụ tham khảo — repository không tồn tại (HTTP 404), không dùng được |

**Lưu ý:** Elvlin/exvius-offline không được xem là chỉ là nguồn tham khảo kỹ thuật mà không đánh giá gói dữ liệu. Các gói dữ liệu của Elvlin là ứng viên cao ưu tiên cho việc bảo toàn nội dung khi có phép sử dụng. Mã nguồn MIT/ISC chỉ áp dụng cho công cụ, không bỏ quyền dữ liệu/tranh ảnh gốc FFBE.

---

## 4. Quy trình thu thập được kiểm soát

1. Xác minh nguồn có sẵn trước khi chấp nhận bất kỳ ứng viên nào.
2. Kiểm tra dung lượng ổ đĩa cục bộ trước khi tải kho lớn.
3. Tạo manifest nguồn gắn phiên bản, checksum SHA-256, vùng, danh mục.
4. Tải bản sao nguồn gốc (immutable) lưu ngoài Git công khai.
5. Không thực thi kho nén, APK, ZIP, hay CPK.
6. Không tải lớn kho lưu trữ bên thứ ba trước khi kiểm tra dung lượng và dung lượng lưu trữ có sẵn.
7. Giữ GL và JP tách biệt.
8. Theo dõi giấy phép và quyền sử dụng.
9. Hỗ trợ tải lại khi bị gián đoạn (resumable downloads).
10. Phát hiện bản sao (duplicate detection).
11. Kiểm tra toàn vẹn kho nén (archive integrity).
12. Trích xuất an toàn (safe extraction).

---

## 5. Cấu trúc thư mục thu thập

```
content-local/sources/<provider>/<revision>/<region>/<category>/   # Bản sao nguồn gốc (bất biến, ngoài Git)
content-local/archives/<provider>/<revision>/                        # Kho nén đã tải (bất biến, ngoài Git)
content-local/raw/<provider>/<revision>/                             # Dữ liệu thô đã trích xuất (bất biến, ngoài Git)
content-local/extracted/<provider>/<revision>/                       # Tài sản đã giải nén (bất biến, ngoài Git)
content-local/normalized/<provider>/<revision>/                      # Dữ liệu đã chuẩn hóa (bất biến, ngoài Git)
content-local/assets/<provider>/<revision>/                          # Tài sản đã xử lý cho Godot (bất biến, ngoài Git)
content-local/staging/<provider>/<revision>/                         # Khu vực tổ chức gói nhập khẩu tạm (bất biến, ngoài Git)
content-local/reports/<provider>/<revision>/                         # Báo cáo thu thập và kiểm kho (có thể commit nếu là tài liệu)
```

---

## 6. Quy tắc Git ignore

Thêm vào `.gitignore`:

```
# Dữ liệu nguồn gốc bên thứ ba (không commit vào Git công khai)
content-local/sources/**
content-local/archives/**
content-local/raw/**
content-local/extracted/**
content-local/normalized/**
content-local/assets/**
content-local/staging/**

# Báo cáo cục bộ (có thể commit nếu là tài liệu)
# content-local/reports/*.md  (tùy chọn, commit nếu là báo cáo tài liệu)
```

Không bao giờ commit kho lớn bên thứ ba, nhị phân trò chơi gốc, tài nguyên bị giới hạn, hoặc dữ liệu trò chơi được bảo vệ vào kho Git công khai.

---

## 7. Trạng thái dung lượng ổ đĩa (2026-12-02)

- ổ hệ thống: 229G tổng, 128G đã dùng, 90G còn trống (59%).
- Dung lượng đủ cho bản sao nguồn nhỏ, nhưng cần kiểm tra trước khi tải DaddyRaegen/ffbe_asset_dump (~3.6 GB) và các gói Elvlin (~18.6 GB theo metadata).

---

## 8. Cổng thoát

- Tất cả nguồn ứng viên đã được xác minh tính sẵn sàng.
- Không tải lớn trước khi kiểm tra dung lượng.
- Bản sao nguồn được bảo lưu bất biến.
- Báo cáo quyền và giấy phép hoàn chỉnh.
