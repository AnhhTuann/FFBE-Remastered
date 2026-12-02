# Theo dõi tiến độ — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-02  
**Nhánh:** `rebuild/v2`  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Trạng thái mốc V2

| Mốc | Tên | Trạng thái | Ngày | Ghi chú |
|-----|-----|-----------|------|---------|
| V2.00 | Project Reboot and Git Workflow | Hoàn thành | 2026-12-02 | Tag `archive/v1-prototype`, nhánh `rebuild/v2`, tài liệu V2 |
| V2.01 | Full Original Data Acquisition | Đang tiến hành (V2.01B.2) | 2026-12-02 | Elvlin rev 39: 32/32 packs downloaded, verified, extracted (21.57 GB / 22.94 GB, 18,090 files). Sao lưu từ xa: 1,131 tệp, ~125 KB, tất cả đã xác minh. V2.01B.2: cứng hóa khôi phục dữ liệu khủng hoảng, kiểm thử hồi phục trên máy mới. |
| V2.02 | Raw Data and Asset Inventory | Chưa bắt đầu | — | Chờ V2.01 |
| V2.03 | Exvius Offline Research | Chưa bắt đầu | — | Chờ V2.02 |
| V2.04 | Original FFBE Mechanics Research | Chưa bắt đầu | — | Chờ V2.03 |
| V2.05 | Game Design Document | Chưa bắt đầu | — | Chờ V2.04 |
| V2.06 | Data Architecture | Chưa bắt đầu | — | Chờ V2.05 |
| V2.07 | Data Normalization and Validation | Chưa bắt đầu | — | Chờ V2.06 |
| V2.08 | Asset Processing and Reconstruction | Chưa bắt đầu | — | Chờ V2.07 |
| V2.09 | Godot Architecture | Chưa bắt đầu | — | Chờ V2.08 |
| V2.10–V2.29 | Hệ thống chơi game, UI, QA, phát hành | Chưa bắt đầu | — | Xem MASTER_ROADMAP.md |

---

## 2. Trạng thái tài liệu V2

| Tài liệu | Đường dẫn | Trạng thái |
|----------|-----------|------------|
| Dự án Charter | `docs/v2/PROJECT_CHARTER.md` | Hoàn thành |
| Lộ trình chính | `docs/v2/MASTER_ROADMAP.md` | Hoàn thành |
| Yêu cầu chủ sở hữu | `docs/v2/OWNER_REQUIREMENTS.md` | Hoàn thành |
| Tiêu chuẩn chất lượng | `docs/v2/QUALITY_STANDARDS.md` | Hoàn thành |
| Kế hoạch thu thập nguồn | `docs/v2/SOURCE_ACQUISITION_PLAN.md` | Hoàn thành |
| Chính sách dự án tham khảo | `docs/v2/REFERENCE_PROJECT_POLICY.md` | Hoàn thành |
| Công cụ thu hoạch manifest | `tools/acquisition/manifest.py` | Hoàn thành |
| Công cụ thu hoạch registry | `tools/acquisition/registry.py` | Hoàn thành |
| Công cụ thu hoạch journal | `tools/acquisition/journal.py` | Hoàn thành |
| Công cụ thu hoạch duplicate | `tools/acquisition/duplicate.py` | Hoàn thành |
| Công cụ thu hoạch downloader | `tools/acquisition/downloader.py` | Hoàn thành |
| Công cụ thu hoạch extractor | `tools/acquisition/extractor.py` | Hoàn thành |
| Công cụ thu hoạch plan | `tools/acquisition/plan.py` | Hoàn thành |
| Công cụ thu hoạch authorization | `tools/acquisition/authorization.py` | Hoàn thành |
| CLI thu hoạch | `tools/acquisition/cli.py` | Hoàn thành |
| Tests thu hoạch (unit) | `tests/acquisition/test_acquisition.py` | Hoàn thành |
| Tests thu hoạch (integration) | `tests/acquisition/test_acquisition_integration.py` | Hoàn thành |
| Quy trình Git | `docs/v2/GIT_WORKFLOW.md` | Hoàn thành |
| Theo dõi tiến độ | `docs/v2/PROGRESS_TRACKER.md` | Hoàn thành |
| Nhật ký quyết định | `docs/v2/DECISION_LOG.md` | Hoàn thành |
| Lộ trình (root) | `ROADMAP.md` | Hoàn thành |
| Nhật ký thay đổi | `CHANGELOG.md` | Hoàn thành |
| Hướng dẫn tác nhân | `AGENTS.md` | Đã cập nhật |
| Tổng quan dự án | `README.md` | Đã cập nhật |
| Kế hoạch dự án | `PROJECT_PLAN.md` | Đã cập nhật |

---

## 3. Cổng quyền (Rights Gate)

- Trạng thái: `not_passed` (runtime_usage và redistribution chờ phê duyệt riêng)
- local_acquisition: Đã phê duyệt cho elvlin/39 (`data/import-approvals/registry.json`)
- Không có nội dung gốc FFBE/Elvlin được nhập vào runtime.
- Không commit tài nguyên bị giới hạn vào Git công khai.

---

## 4. Các blocker đang có

| Blocker | Mức độ | Chi tiết |
|---------|--------|----------|
| Quyền gate `not_passed` (runtime_usage/redistribution) | Cao | Chưa có entry phê duyệt riêng cho runtime_usage hoặc redistribution; không có LICENSE ở bất kỳ nguồn nào |
| Dung lượng kho lớn | Trung bình | DaddyRaegen/ffbe_asset_dump ~3.6 GB; cần kiểm tra dung lượng ổ đĩa trước khi tải |
| spriters-resource.com bị chặn | Trung bình | HTTP 403; không thể kiểm tra tài sản sprite từ nguồn này |

---
## 5. Kết quả V2.01B (thực tế)

| Chỉ số | Giá trị |
|--------|---------|
| Nguồn | Elvlin/exvius-offline (rev 39, version 2026.11.29.38) |
| Packs đang xử lý | 32 / 32 |
| Packs đã tải xuống | 32 / 32 |
| Packs đã xác minh checksum | 32 / 32 |
| Packs đã trích xuất | 32 / 32 |
| Dung lượng tải xuống | 21,566,251,786 bytes (21.57 GB) |
| Dung lượng đã trích xuất | 22,938,999,848 bytes (22.94 GB) |
| Số tệp thực tế | 18,090 |
| Tệp duy nhất (theo SHA-256) | 14,539 |
| Tệp trùng lặp | 3,551 |
| Dung lượng ổ đĩa còn trống | 48 GB |
| Đường dẫn kho lưu trữ | `content-local/archives/elvlin/39/` |
| Đường dẫn đã trích xuất | `content-local/extracted/elvlin/39/` |
| Báo cáo kho lưu trữ | `content-local/reports/v201b-inventory.md` |

---

## 6. Sao lưu (Backup) V2.01B.2

| Chỉ số | Giá trị |
|--------|---------|
| Kho lưu trữ từ xa | `https://github.com/AnhhTuann/FFBE-Remastered-Data` (PRIVATE) |
| Snapshot ID | `5ad80e6e` |
| Remote commit | `e700630f8bad02a9d17acce5083a45c386ef4cef` |
| Tệp đủ điều kiện sao lưu | 1,131 (dự án sở hữu + siêu dữ liệu an toàn) |
| Dung lượng đã tải lên | ~66.90 KB |
| Tệp bị hạn chế (không sao lưu từ xa) | 19,674 (kho chứa Elvlin, kỹ năng tác giả, v.v.) |
| Trạng thái xác minh | Tất cả tệp đã xác minh OK |
| Chương trình CLI sao lưu | `tools/backup/cli.py` (plan, backup, verify, restore, restore-plan, snapshots, remote-snapshots, fresh-machine-recovery) |
| Công cụ quét phân loại | `tools/backup/scanner.py` |
| Công cụ upload | `tools/backup/uploader.py` |
| Công cụ khôi phục | `tools/backup/restore.py` |
| Nhật ký sao lưu | `content-local/sources/backup-journal.json` (gitignored) |
| Chụp ảnh sao lưu | `content-local/sources/snapshots/` (gitignored) |
| Snapshots trên remote | `snapshots/{snapshot_id}.json` + `recovery-index.json` trong kho riêng |
| Tests sao lưu | `tests/backup/test_backup.py` — 30/30 passed |
| Kiểm thử máy mới | 1,131/1,131 tệp đã khôi phục và xác minh SHA-256 |

---

## 7. Hỗ trợ sao lưu ổ cứng ngoài (về_documentation)

| Chỉ số | Giá trị |
|--------|---------|
| Luồng làm việc | Sao lưu tiến bộ vào ổ cứng ngoài, xác minh SHA-256 |
| Quy tắc | Không xóa dữ liệu nguồn sau khi sao lưu; chỉ khai báo sao lưu tồn tại khi đích thực tế đã được cung cấp và xác minh |
| Ưu tiên | Lưu trữ bộ lưu trữ gốc đã xác minh thay vì sao lưu cả bộ lưu trữ và đã trích xuất |

---

## 8. Lệnh tiếp theo

- Không tự động bắt đầu V2.01C. Chờ chủ sở hữu xem xét V2.01B.
- Quyền runtime_usage và redistribution cần được cấp riêng trước khi có thể hợp nhất dữ liệu vào runtime.
- V2.01B.2 đã hoàn thành: cứng hóa khôi phục dữ liệu khủng hoảng và kiểm thử trên máy mới.
