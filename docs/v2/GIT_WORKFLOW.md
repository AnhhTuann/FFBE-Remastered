# Quy trình Git — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Nhánh hiện tại

- Nhánh phát triển: `rebuild/v2`
- Checkpoint V1: tag `archive/v1-prototype` (HEAD `f9f4ed5`)
- Nhánh `main` giữ nguyên tại `6232acab9fa75fafd8a7c9a2099a1c94c08fa51e`, không được hợp nhất tự động.

---

## 2. Quy trình tự động commit và push (được chủ sở hữu cho phép)

Chủ sở hữu FFBE Remastered Cho phép tự động commit và push sau mỗi batch triển khai trong phạm vi V2 được cho phép. Sau mỗi batch:

1. Xem Git status.
2. Xem tất cả thay đổi (diff).
3. Chạy kiểm thử và kiểm chứng liên quan.
4. Kiểm tra secrets và nội dung bị giới hạn (không có nhị phân FFBE gốc, tài nguyên bị hạn chế, hoặc dữ liệu trò chơi được bảo vệ trong Git công khai).
5. Cập nhật tài liệu tiến độ dự án (`docs/v2/PROGRESS_TRACKER.md`, `docs/v2/DECISION_LOG.md`).
6. Chỉ stage các file thuộc về nhiệm vụ hiện tại. Không bao giờ commit thay đổi không liên quan của người dùng.
7. Tạo Conventional Commit.
8. Push lên nhánh phát triển đang hoạt động (`rebuild/v2`).
9. Xác minh commit tồn tại trên kho từ xa.
10. Báo cáo SHA commit và URL GitHub.

Không hỏi lại về commit hoặc push khi thay đổi nằm trong phạm vi được cho phép.
Không bao giờ force push hoặc tự động hợp nhất vào `main`.
Không bao giờ tạo ra kết quả kiểm thử hoặc push thành công giả mạo.
Nếu kiểm chứng thất bại, sửa vấn đề trong phạm vi hoặc báo cáo batch bị chặn.

---

## 3. Quy tắc nhánh

- Không ghi đè nhánh hiện có.
- Không xóa thay đổi cục bộ.
- Không sử dụng lệnh Git phá hủy (force push, reset cứng, v.v.).
- Không xóa hoặc viết lại bản hiện thực V1 trong V2.00.
- Nếu các thay đổi không liên quan chưa commit ngăn cản chuyển đổi an toàn, báo cáo blocker thay vì reset hoặc xóa chúng.

---

## 4. Định dạng commit

Sử dụng Conventional Commits:

```
<type>(<scope>): <mô tả ngắn gọn>
```

Ví dụ: `chore(v2.00): establish data-first restoration roadmap and development workflow`

Loại: `feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `build`, `ci`.

Phạm vi (scope): `v2.00`, `v2.01`, `docs`, `git`, `data`, `asset`, v.v.

---

## 5. Checkpoint V1

Tag `archive/v1-prototype` được tạo tại HEAD V1 (`f9f4ed5`) trên nhánh `phase-6-event-center-collaboration`. Tag này là bản sao an toàn của V1 và không được xóa hoặc ghi đè.
