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
| V2.01 | Full Original Data Acquisition | Đang thực hiện (V2.01A.1) | 2026-12-02 | Công cụ thu hoạch đã cứng hóa (downloader, extractor, manifest, plan, registry, journal, authorization, CLI), tests 58/58 (bulk download chờ cổng quyền) |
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

- Trạng thái: `not_passed`
- Không có nội dung gốc FFBE/Elvlin được nhập vào runtime.
- Không có giấy phép phân phối rõ ràng cho bất kỳ nguồn nào.
- Không commit tài nguyên bị giới hạn vào Git công khai.

---

## 4. Các blocker đang có

| Blocker | Mức độ | Chi tiết |
|---------|--------|----------|
| Quyền gate `not_passed` | Cao | Không có entry phê duyệt trong `data/import-approvals/registry.json`; không có LICENSE ở bất kỳ nguồn nào |
| Dung lượng kho lớn | Trung bình | DaddyRaegen/ffbe_asset_dump ~3.6 GB; cần kiểm tra dung lượng ổ đĩa trước khi tải |
| spriters-resource.com bị chặn | Trung bình | HTTP 403; không thể kiểm tra tài sản sprite từ nguồn này |

---

## 5. Batch tiếp theo được đề xuất (V2.01)

Không tự động bắt đầu V2.01. Chờ chủ sở hữu xem xét V2.00.
