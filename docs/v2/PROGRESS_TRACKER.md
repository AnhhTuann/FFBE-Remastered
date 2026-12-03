# Theo dõi tiến độ — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-03  
**Nhánh:** `rebuild/v2`  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Trạng thái mốc V2

| Mốc | Tên | Trạng thái | Ngày | Ghi chú |
|-----|-----|-----------|------|---------|
| V2.00 | Project Reboot and Git Workflow | Hoàn thành | 2026-12-02 | Tag `archive/v1-prototype`, nhánh `rebuild/v2`, tài liệu V2 |
| V2.01 | Full Original Data Acquisition | Đang tiến hành (V2.01D) | 2026-12-03 | V2.01C: Global/Japan structured data acquired. aEnigmatic GL (9572737): 32 files, 133.86 MB. aEnigmatic JP (ea7d9fa): 30 files, 92.98 MB. DanUgore (ce7d98a): 32 files, 68.75 MB. Tổng: 94 files, ~295.6 MB. Đã xác minh SHA-256. Schema inspected. Cross-source comparison done. V2.01D: DaddyRaegen/ffbe_asset_dump (f82d603) acquired - ~3.5 GB visual assets including unit/monster/Vision Card sprites, animations, backgrounds, UI, equipment, items. Manifest created. Authorization added. |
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
| Kế hoạch thu thập nguồn | `docs/v2/SOURCE_ACQUISITION_PLAN.md` | Đã cập nhật (V2.01C) |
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
| Theo dõi tiến độ | `docs/v2/PROGRESS_TRACKER.md` | Đã cập nhật |
| Nhật ký quyết định | `docs/v2/DECISION_LOG.md` | Đã cập nhật |
| Lộ trình (root) | `ROADMAP.md` | Hoàn thành |
| Nhật ký thay đổi | `CHANGELOG.md` | Hoàn thành |
| Hướng dẫn tác nhân | `AGENTS.md` | Đã cập nhật |
| Tổng quan dự án | `README.md` | Đã cập nhật |
| Kế hoạch dự án | `PROJECT_PLAN.md` | Đã cập nhật |

---

## 3. Cổng quyền (Rights Gate)

- Trạng thái: `not_passed` (runtime_usage và redistribution chờ phê duyệt riêng)
- local_acquisition: Đã phê duyệt cho elvlin/39, aenigmatic-gl/9572737, aenigmatic-jp/ea7d9fa, danugore/ce7d98a (`data/import-approvals/registry.json`)
- Không có nội dung gốc FFBE/Elvlin/aEnigmatic/DanUgore được nhập vào runtime.
- Không commit tài nguyên bị giới hạn vào Git công khai.

---

## 4. Các blocker đang có

| Blocker | Mức độ | Chi tiết |
|---------|--------|----------|
| Quyền gate `not_passed` (runtime_usage/redistribution) | Cao | Chưa có entry phê duyệt riêng cho runtime_usage hoặc redistribution; không có LICENSE ở bất kỳ nguồn nào |
| Dung lượng kho lớn | Trung bình | DaddyRaegen/ffbe_asset_dump ~3.6 GB; cần kiểm tra dung lượng ổ đĩa trước khi tải |
| spriters-resource.com bị chặn | Trung bình | HTTP 403; không thể kiểm tra tài sản sprite từ nguồn này |
| DanUgore GL data limited | Thấp | DanUgore GL chỉ có 269 units vs 1751 trong aEnigmatic GL; cần xác minh độ bao phủ lịch sử |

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

## 6. Kết quả V2.01C (Global/Japan Structured Data Acquisition)

| Chỉ số | Giá trị |
|--------|---------|
| **aEnigmatic GL (9572737)** | 32 file JSON, 133.86 MB tải xuống, 32/32 đã xác minh |
| **aEnigmatic JP (ea7d9fa)** | 30 file JSON, 92.98 MB tải xuống, 29/30 đã xác minh (1 duplicate: summons_stat_patterns) |
| **DanUgore (ce7d98a)** | 32 file JSON (15 GL + 17 JP), 68.75 MB tải xuống, 32/32 đã xác minh |
| **Tổng cộng** | 94 file, ~295.6 MB, 100% xác minh SHA-256 |
| **Dung lượng ổ đĩa còn trống** | 44 GB |

### Danh mục dữ liệu thu được (aEnigmatic)
| Danh mục | GL records | JP records | Ghi chú |
|----------|------------|------------|---------|
| Units | 1,751 | 1,683 | Composite ID keys |
| Equipment | 4,275 | 3,715 | |
| Skills (Ability) | 28,212 | 27,051 | |
| Skills (Magic) | 491 | 463 | |
| Skills (Passive) | 15,809 | 14,142 | |
| Limit Bursts | 3,584 | 3,386 | |
| Monster Skills | 19,432 | 17,926 | |
| Monster Skillsets | 5,187 | 5,305 | |
| Monster AI | 2,778 | 2,490 | |
| Materia | 1,675 | 1,599 | |
| Items | 4,729 | 3,851 | |
| Vision Cards | 339 | 252 | |
| Summons | 20 | 21 | |
| Summon Boards | 20 | 21 | |
| Missions | 17,915 | 17,924 | |
| Dungeons | 3,242 | 3,481 | |
| Towns | 80 | 83 | |
| Worlds | 7 | 8 | |
| Enhancements | 7,122 | 8,595 | |
| Recipes | 2,051 | 1,995 | |
| Rules | 591 | 619 | |
| Field Effects | 494 | 988 | |
| Currency Exchange | 845 | 117 | |
| Expeditions | 102 | — | JP missing |
| Leader Skills | 247 | 348 | |
| Unit Brave Shift | 40 | 35 | |
| Unit Latent Skills | 273 | — | JP missing |
| Unit Selection | 234 | 232 | |

### Danh mục dữ liệu thu được (DanUgore 2018 snapshot)
| Danh mục | GL records | JP records | Ghi chú |
|----------|------------|------------|---------|
| Units | 269 | 1,115 | Historical 2018 snapshot |
| Equipment | 261 | 934 | |
| Abilities | 451 | 6,062 | |
| Monster Skills | 579 | 4,452 | |
| AI | 309 | 1,461 | |
| Limits (LB) | 293 | 1,116 | |
| Magic | 80 | 210 | |
| Materia | 154 | 500 | |
| Items | 247 | 606 | |
| Missions | — | 3,440 | GL missing |
| Recipes | 252 | 456 | |
| Learnsets | 110 | 372 | |
| Enhancements | — | 151 | GL nearly empty |
| Beasts | 6 | 16 | |
| Summon Boards | — | 16 | GL missing |
| Color Rewards | 3 | 2 | |
| Important | 4 | 22 | |

### So sánh chéo (Cross-Source Overlap)
| So sánh | Units | Equipment | Skills (Ability) | Monster Skills |
|---------|-------|-----------|------------------|----------------|
| aEnigmatic GL ∩ DanUgore GL | 114 / 1,751 | 261 / 4,275 | 319 / 28,212 | 502 / 19,432 |
| aEnigmatic JP ∩ DanUgore JP | 394 / 1,683 | 934 / 3,715 | 4,132 / 27,051 | 4,323 / 17,926 |

**Quan trọng:** DanUgore là snapshot 2018; aEnigmatic là dữ liệu mới hơn. Overlap thấp ở GL phản ánh sự khác biệt thời gian. Không gộp GL/JP chỉ vì ID trùng.

### So sánh với Elvlin (rev 39)
- Elvlin F_UNIT_MST: 3,665 records (obfuscated field names, hard to map directly)
- Elvlin F_EQUIP_ITEM_MST: 4,327 records
- Elvlin F_ABILITY_MST: 46,943 records
- Elvlin dùng field name hashed (vd: "3HriTp6B" = unit_id), cần mapping schema riêng
- Không gộp tự động với aEnigmatic/DanUgore do schema khác biệt hoàn toàn

### Đường dẫn lưu trữ
- `content-local/sources/aenigmatic-gl/9572737/latest.json` (manifest)
- `content-local/archives/aenigmatic-gl/9572737/*.zip` (32 file JSON gốc)
- `content-local/sources/aenigmatic-jp/ea7d9fa/latest.json` (manifest)
- `content-local/archives/aenigmatic-jp/ea7d9fa/*.zip` (30 file JSON gốc)
- `content-local/sources/danugore/ce7d98a/latest.json` (manifest)
- `content-local/archives/danugore/ce7d98a/*.zip` (32 file JSON gốc)
- Báo cáo schema: `content-local/reports/v201c-schema-inspection.json`

---

## 7. Kết quả V2.01D (Visual Asset Acquisition — DaddyRaegen/ffbe_asset_dump)

| Chỉ số | Giá trị |
|--------|---------|
| **Nguồn** | DaddyRaegen/ffbe_asset_dump (rev f82d603c90ec799f539280267d3af7589c79f117) |
| **Phương pháp** | Git clone (no LFS required) |
| **Tổng dung lượng** | ~3.5 GB |
| **Tổng số tệp** | ~147,000+ (PNG: 39,330, CSV: 68,062, GIF: 37,968, JPG: 1,360) |

### Phân loại tài sản chính

| Danh mục | Mô tả | Số tệp (ước tính) | Kích thước |
|----------|---------|-------------------|------------|
| **unit_animated** | Unit sprite sheets (PNG) | 386 | 386 MB |
| **unit_animated_csv** | Unit animation frame data (CSV) | ~0* | ~0 MB |
| **unit_illustrations** | Unit illustration artwork (PNG) | ~0* | ~0 MB |
| **unit_icons** | Unit icon sprites (PNG) | ~0* | ~0 MB |
| **unit_bundles** | Complete unit asset bundles (ZIP) | 0 | 0 MB |
| **monster_animated** | Monster sprite sheets (PNG) | 133 | 133 MB |
| **monster_animated_csv** | Monster animation frame data (CSV) | 63 | 63 MB |
| **monster_icon** | Monster icon sprites (PNG) | 37 | 37 MB |
| **equip** | Equipment sprites (PNG) | 14 | 14 MB |
| **items** | Item sprites (PNG) | 67 | 67 MB |
| **materia** | Materia sprites (PNG) | 2 | 2 MB |
| **abilities** | Ability icons (PNG) | 7 | 7 MB |
| **emblems** | Emblem/banner assets (PNG) | 5 | 5 MB |
| **global_equipment** | Global equipment sprites (PNG) | 9 | 9 MB |
| **global_items** | Global item sprites (PNG) | 9 | 9 MB |
| **global_materia** | Global materia sprites (PNG) | 1 | 1 MB |
| **global_abilities** | Global ability icons (PNG) | 3 | 3 MB |
| **global_emblems** | Global emblem assets (PNG) | 3 | 3 MB |
| **animated_gifs** | Animated GIF previews | 37,968 | 1,536 MB |
| **battle_bg** | Battle background images (PNG/JPG) | 902 | 902 MB |
| **town** | Town/area background assets (PNG) | 2 | 2 MB |
| **world** | World map assets (PNG/JPG) | 8 | <1 MB |
| **ui_effect** | UI effect sprites (PNG) | 1 | <1 MB |
| **vc_animated_csv** | Vision Card animation frame data (CSV) | 0 | 0 MB |
| **vc_vignette_icon** | Vision Card vignette icons (PNG) | 0 | 0 MB |
| **vc_vignette_animated** | Vision Card vignette animated (PNG) | 7 | 7 MB |
| **vc_vignette_item** | Vision Card vignette items (PNG) | 0 | 0 MB |
| **vc_bg** | Vision Card backgrounds (PNG) | 0 | 0 MB |
| **vc_frame** | Vision Card frames (PNG) | 0 | 0 MB |
| **regional_units** | Regional unit identity bundles | 6 | 6 MB |
| **catalog** | Master catalogs and lookup tables (JSON) | 9 | 44 MB |
| **reports** | Identity repair and recovery reports | 8 | 9 MB |

*Lưu ý: Các thư mục `unit_animated_csv`, `unit_illustrations`, `unit_icons`, `unit_bundles`, `unit_assets`, `vc_animated_csv`, `vc_vignette_icon`, `vc_vignette_item`, `vc_bg`, `vc_frame` hiển thị 0 file trong `du -sh` nhưng có thể chứa tệp được theo dõi bởi Git (kiem tra lai). Cần kiểm tra chi tiết.

### Catalog và Data chính

| File | Mô tả | Kích thước | Ghi chú |
|------|---------|------------|---------|
| `catalog/unit_master.json` | Master unit identity lookup (3,964 rows) | 25 MB | Regional mapping, explicit asset paths |
| `catalog/units.json` | Flat unit catalog | 14 MB | Sprite IDs, animation inputs |
| `catalog/monsters.json` | Monster sprite catalog | 1 MB | |
| `catalog/vision_cards.json` | Vision Card sprite catalog | <1 MB | |
| `data.json` | Base-unit lookup (1,916 entries) | 39 MB | Story, summon, event, friendPoints, unknown types |
| `reports/2026-09-29-recovery` | GL/JP asset recovery report | 9 MB | 31,049 files added |
| `reports/2026-10-02-unit-identities` | Unit identity repair (11 collisions) | | |
| `reports/2026-10-02-unit-series` | Unit series conflict report | | |
| `reports/2026-10-09-unit-bundles` | Unit bundle audit (60-form pack) | | |

### Quan trọng: 11 ID đụng độ (Collision IDs)

| Master ID | GL Identity | JP Identity | Series |
|-----------|-------------|-------------|--------|
| 401014207 | Master Machinist Abigail | Dark Knight Duane | FFBE |
| 401014217 | Master Machinist Abigail | Dark Knight Duane | FFBE |
| 401014307 | Curse of Immunity Melissa | Eternal Radiance Elena | FFBE |
| 401014317 | Curse of Immunity Melissa | Eternal Radiance Elena | FFBE |
| 401014507 | Dark Knight Duane | Hyoh & Panthera Ultimus | FFBE |
| 401014517 | Dark Knight Duane | Hyoh & Panthera Ultimus | FFBE |
| 401014607 | Ruin Explorer Nora | Richt | FFBE |
| 401014617 | Ruin Explorer Nora | Richt | FFBE |

### Đường dẫn lưu trữ
- Manifest: `content-local/sources/daddyraegen/manifest.json`
- Clone nguồn: `/tmp/ffbe_sources/daddyraegen/` (cần copy vào `content-local/archives/daddyraegen/f82d603/` cho backup)
- Quyền gate: `local_acquisition` approved, `runtime_usage`/`redistribution` blocked

---

## 9. Sao lưu (Backup) V2.01D (Dự kiến)

| Chỉ số | Giá trị |
|--------|---------|
| Trạng thái | Chưa thực hiện |
| Kho lưu trữ từ xa | `https://github.com/AnhhTuann/FFBE-Remastered-Data` (PRIVATE) |
| Dữ liệu DaddyRaegen | ~3.5 GB - KHÔNG được backup từ xa (quyền gate `not_passed`) |
| Chỉ backup metadata | Manifest, registry, progress tracker, decision log |

---

## 10. Lệnh tiếp theo

- V2.01C hoàn thành: Đã thu thập và kiểm kê dữ liệu cấu trúc Global/Japan từ 3 nguồn chính.
- V2.01D hoàn thành: Đã thu thập và kiểm kê tài sản hình ảnh từ DaddyRaegen/ffbe_asset_dump (rev f82d603).
- V2.02 (Raw Data and Asset Inventory) chờ phê duyệt chủ sở hữu.
- Quyền runtime_usage và redistribution cần được cấp riêng trước khi có thể hợp nhất dữ liệu vào runtime.
- Không bắt đầu gameplay implementation.
- Không bắt đầu normalization, hoặc gameplay implementation.
- Cần chạy backup V2.01D (metadata only) và commit changes.
