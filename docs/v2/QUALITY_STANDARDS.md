# Tiêu chuẩn chất lượng — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Nguyên tắc cốt lõi

Một tính năng **không bao giờ** được coi là hoàn thành chỉ vì:

- Một màn hình tồn tại.
- Một nút bấm hoạt động.
- Một synthetic fixture tải được.
- Một khẳng định tự động vượt qua.
- Một chụp ảnh màn hình được lưu lại.
- Một bản dựng khởi động thành công.

Các khía cạnh sau phải được theo dõi độc lập:

- Hoàn thành dữ liệu (Data completeness)
- Hoàn thành tài sản (Asset completeness)
- Độ trung thực chơi game gốc (Original gameplay fidelity)
- Thực sự có thể chơi (Actual playability)
- Chất lượng trực quan (Visual quality)
- Chất lượng mã (Code quality)
- Hiệu suất (Performance)
- Toàn vẹn lưu (Save integrity)
- Địa phương hóa (Localization)
- Sẵn sàng sản xuất (Production readiness)

Phân biệt các trạng thái: missing, researched, prototype, partially implemented, implemented, verified, owner-approved.

Yêu cầu bằng chứng thực cho mọi việc claim hoàn thành. Không invent phần trăm tiến độ.

---

## 2. Thang trạng thái hoàn thành

| Trạng thái | Ý nghĩa | Yêu cầu bằng chứng |
|-----------|---------|-------------------|
| Missing | Chưa có hoặc không rõ | — |
| Researched | Đã nghiên cứu nguồn | URL nguồn, bản sửa, ngày, khu vực |
| Prototype | Bản nguyên mẫu | Mã chạy được, không phải nội dung gốc |
| Partially implemented | Một phần đã triển khai | Danh sách tính năng đã làm / chưa làm |
| Implemented | Đã triển khai đầy đủ | Mã, kiểm thử, tài liệu |
| Verified | Đã xác thực | Bằng chứng độc lập, chéo kiểm tra |
| Owner-approved | Chủ sở hữu phê duyệt | Ghi chép phê duyệt, ngày |

---

## 3. Các điều kiện chốt chung (áp dụng mọi mốc V2)

1. Nhánh được tạo từ commit đã xác thực của mốc trước, không từ `main`.
2. Không đẩy, hợp nhất mạnh, đặt lại cứng, `git clean`, hoặc thay đổi `main`.
3. Nội dung runtime chỉ là `SYNTHETIC_FIXTURE` hoặc `REMASTERED_DESIGN` cho đến khi cổng quyền được chuyển đổi.
4. Kiểm thử Godot toàn bộ thoát mã 0, không có `SCRIPT_ERROR` hoặc `Parse Error`.
5. Kiểm thử tiêu cực (`FFBE_TEST_NEGATIVE_CONTROL=1`) thoát mã 1 như thiết kế.
6. Kiểm thử Python toàn bộ thoát mã 0.
7. Báo cáo địa phương hóa: `status: pass`, không có khóa bị thiếu, không có sự không khớp dấu giữ chỗ.
8. Chụp ảnh trực quan thực với số dòng lỗi runtime bằng 0; không sử dụng ảnh mô phỏng.
9. Kiểm tra `git diff --check` thoát mã 0.
10. Cổng nhập khẩu fail-closed; sổ phê duyệt độc lập với gói nhập vào.
11. Không có tài nguyên gốc FFBE bị giới hạn trong commit/push công khai.

---

## 4. Tiêu chuẩn theo dimensión

### Dữ liệu
- Mọi bản ghi phải có định danh `kind:REGION:native_id@form`.
- GL và JP được tách biệt, không hợp nhất tự động.
- Mọi bản ghi phải có `verification_status` và `provenance`.
- Không có bản ghi nào được đánh dấu `VERIFIED` trừ khi có bằng chứng độc lập.

### Tài sản
- Mọi tài sản phải có nguồn gốc (provenance), bản sửa, checksum.
- Tài sản bị giới hạn được lưu ngoài Git công khai.
- Không upscale pixel-art mà không có bằng chứng.

### Chơi game gốc
- Mọi cơ chế gốc phải có nguồn bằng chứng, không được giả dữ liệu bị thiếu.
- Phân biệt `ORIGINAL_RULE`, `REMASTERED_ADAPTATION`, `CUSTOM_EXTENSION`.

### Có thể chơi thực tế
- Phải có luồng chơi từ đầu đến cuối trên cả Windows và Linux.
- Không phụ thuộc server trực tuyến cho gameplay thông thường.

### Chất lượng mã
- Tuân thủ GDScript và Python style của dự án.
- Không có secrets hoặc khóa trong mã.
- Tất cả hàm công khai phải có docstring hoặc comment mục đích.

### Lưu trữ
- Ghi nguyên tử (atomic write), bản sao lưu trước khi ghi, khôi phục nếu lỗi.
- Hỗ trợ migration định dạng lưu versioned.

### Địa phương hóa
- Tất cả khóa hiển thị phải có bản dịch trong EN, VI, JA.
- Không có dấu giữ chỗ không khớp.

### Sẵn sàng sản xuất
- Bản dựng Windows và Linux thực tế khởi động.
- Báo cáo phục vụGL/JP theo danh mục và thời đại.
- Công khai mức độ bản quyền và nội dung bị giới hạn.

---

## 5. Cấm

- Không invent số liệu, hình ảnh, animation, hoặc kết quả kiểm thử.
- Không bypass DRM, xác thực, hoặc quyền truy cập.
- Không redistribute tài nguyên bản quyền không có phép.
- Không commit kho lớn bên thứ ba, nhị phân gốc, hoặc tài nguyên bị bảo vệ vào Git công khai.
