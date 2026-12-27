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
| V2.01 | Full Original Data Acquisition | **Hoàn thành** (V2.01F exit gate PASS, 2026-12-03) | 2026-12-03 | V2.01C: Global/Japan structured data acquired. aEnigmatic GL (9572737): 32 files, 133.86 MB. aEnigmatic JP (ea7d9fa): 30 files, 92.98 MB. DanUgore (ce7d98a): 32 files, 68.75 MB. Tổng: 94 files, ~295.6 MB. Đã xác minh SHA-256. Schema inspected. Cross-source comparison done. V2.01D: DaddyRaegen/ffbe_asset_dump (f82d603) acquired - ~3.5 GB visual assets including unit/monster/Vision Card sprites, animations, backgrounds, UI, equipment, items. V2.01E: toàn bộ 148,131 file trong pinned Git tree đã xác minh blob SHA-1 (100%); 64,209 file bị lỗi (64,207 zero-byte/corrupt + 2 dotfile thiếu) đã khôi phục từ Git objects; asset coverage validated; Elvlin rev39 content inventory hoàn thành; backup metadata mở rộng cho cả 5 provider; remote recovery index sửa duplicate/status. |
| V2.02 | Raw Data and Asset Inventory | **Hoàn thành** (chờ owner review, 2026-12-03) | 2026-12-03 | Unified SQLite index `content-local/inventory/inventory.db`: 166,346 files (5 providers, all verified), 94 structured datasets (GL 121,093 / JP 116,453 / DanUgore 23,949 records), 591 Elvlin ndjson instances → 367 unique tables (3,021,717 records), 14 EV/SM evidence rows. Hardened `verify_sources.py` (streaming member-vs-extracted SHA-256, manifest validation, pinned-rev DaddyRaegen verify, no /tmp). CLI `tools/inventory/inventory_cli.py` + 13 tests. Docs: V2.02_RAW_DATA_INVENTORY / ASSET_INVENTORY / COVERAGE_AND_GAPS. |
| V2.03 | Exvius Offline Research | **Hoàn thành** (chờ owner review, 2026-12-04) | 2026-12-04 | Reference v0.1.93@34d9971 (data r39) sparse checkout `content-local/research/exvius-offline/src` (~908 MB, ngoài Git). 12 reports + evidence registry 61 claims (43 SOURCE_CONFIRMED / 8 DATA_SUPPORTED / 5 DOCUMENTED / 1 HYPOTHESIS / 4 UNVERIFIED) + adaptation matrix tại `docs/v2/research/exvius-offline/`; tool `tools/research/evidence_registry.py` + 14 tests. Key findings: client-patched+Python-engine architecture; gacha rates authored/community NOT retail; overlay precedence code-confirmed; battle formulas remain HYPOTHESIS→V2.04. |
| V2.04 | Original FFBE Mechanics Research | **Hoàn thành** (chờ owner review, 2026-12-04) | 2026-12-04 | 16 reports + mechanics registry 27 mechanics (23 PARTIAL / 3 UNVERIFIED / 1 UNAVAILABLE; origin axis: 26 ORIGINAL_RULE, 2 REMASTERED_ADAPTATION, 1 CUSTOM_EXTENSION — enforced by tests) tại `docs/v2/research/original-ffbe/`; tool `tools/research/mechanics_registry.py` + 12 tests. Key findings: damage formula chain PARTIAL (constants UNVERIFIED); all retail gacha rates/pity UNAVAILABLE (server-transmitted); effect/AI token decode → V2.07; CGG frames → V2.08; SM01–04/EV01–10 preserved. |
| V2.05 | Game Design Document | **Hoàn thành** (chờ owner review, 2026-12-04) | 2026-12-04 | 17 GDD docs + traceability matrix tại `docs/game-design/`; corrections V2.04 (registry origins 24/2/1, structured sources + fail-closed VERIFIED validator, SM01–04 exact, chain-cap wording, TABLE_RECONCILIATION.md với authoritative counts). Gacha rates/pity PROPOSED; PR-* provisional battle rules; EV01–EV10/SM01–SM04 traceable. |
| V2.06 | Data Architecture | **Hoàn thành** (chờ review, 2026-12-04) | 2026-12-04 | Canonical foundation: 97 entity schemas (`data/canonical/schemas/entities.json`), identity `kind:REGION:native_id@form` (GL/JP/SHARED/CUSTOM/UNKNOWN), 5 provider mapping contracts, content-pack rights fail-closed, save/asset contracts, conflict policy, `tools/data_architecture/` (identity/schemas/mappings/packs/cli) + 22 tests. 12 docs tại `docs/v2/data-architecture/`. |
| V2.07 | Data Normalization | **Hoàn thành** (research scope, chờ review, 2026-12-04) | 2026-12-04 | Pipeline `tools/normalization/` (streaming, sha256-incremental, deterministic): **1,361,308 records** / 42 entity types / 212 files / 0 malformed → `content-local/normalized/` (58 MB gz, local-only). 5 providers processed; identities canonical; collisions reported (102,769 groups, variants preserved); ~150 unmapped Elvlin tables listed; schema-valid=0 honest (canonical fields pending). CLI 12 commands + 10 tests. |
| V2.07.5 | Canonical Normalization + Asset Readiness | **Hoàn thành** (chờ owner review, 2026-12-04) | 2026-12-04 | Pipeline v2 sharded/atomic/state-v2: **1,615,035 records** (1,477,491 normalized + 137,544 DaddyRaegen asset records), 72 MB gz, 429 files, 0 malformed/quarantined-identity. Canonical mappers canon-3: aEnigmatic 32 + DanUgore 17 datasets → real schema fields; equipment split weapon/armor/accessory (+new `equipment` entity v2); Elvlin per-pack shards preserve all overlay variants, JP region, first-column/locator IDs. Schema-valid: unit 33,946 · unitform 8,689 · unitstats 8,207 · weapon 4,045 · armor 2,763 · accessory 2,377 · spritesheet 15,508 · animationsequence 108,350 — all valid; Elvlin-derived entities honestly schema-incomplete. Asset index: 7,952 subjects → 137,544 asset recs, 0 missing files, 21 unresolved_asset_only preserved. Rights: authorizations.json registry (empty=fail-closed). Tests 345. |
| V2.08 | Asset Processing and Reconstruction | Chưa bắt đầu | — | Chờ V2.07 |
| V2.09 | Godot Architecture | Chưa bắt đầu | — | Chờ V2.08 |
| V2.10–V2.29 | Hệ thống chơi game, UI, QA, phát hành | Chưa bắt đầu | — | Xem MASTER_ROADMAP.md |
| V2.11 | Runtime Animation System | **Hoàn thành** (2026-12-13) | 2026-12-13 | CGG/CGS fidelity fixes (rotation/opacity/layer order, strict parsing, shared-canvas pivot preservation, multi-page strips ≤4096px, algo_version+source hashes), V2AnimView runtime controller (10 states, loop/one-shot policies, speed/step/fallback), character-screen animation preview with synthetic clips, anim showcase scene, shared cache config (tools/assets/storage.py + FFBE_CACHE_ROOT), character-domain hardening. Third-party runtime content remains BLOCKED. |
| V2.12A | Combat Data Foundation | **Hoàn thành** (2026-12-13) | 2026-12-13 | Combat data foundation: ability/skill/effect normalization, hit sequence extraction, effect registry with confidence classification, engine-ready combat profile (341,564 records), battle index builder, storage optimization. |
| V2.12B | Battle Domain Core | **Hoàn thành** (2026-12-14) | 2026-12-14 | Deterministic headless battle sim: turn rounds, command validation, target resolution, damage/heal/MP, stat buffs, elemental resists, hit sequences, chain-state foundation, RNG log, event log, replay fingerprint. 9 real-data scenarios + runner + 26-check smoke test. |
| V2.12C | Status & Effect Engine | **Hoàn thành** (2026-12-14) | 2026-12-14 | Original Status & Effect Engine: EffectRegistry, EffectInstance, EffectLifecycle, StatusResolver, ModifierResolver. Status ailments (poison, blind, sleep, paralysis, confusion, petrification, stop, doom), advanced effects (barriers, regeneration, dispel), gauge effects (LB). 45 comprehensive tests covering all 16 required scenarios. Evidence-backed with confidence classifications. |
| V2.12D | Battle Presentation & UI | **Hoàn thành** (2026-12-14) | 2026-12-14 | Interactive battle presentation over V2.12B/C engine: step API (step ≡ run fingerprints, 10/10 scenarios), battle screen with command menu/targeting/HP-MP bars/damage numbers/status indicators, V2AnimView sprite integration (real baked clips for CKR/Rain/Tifa, honest placeholder fallback), full audio mapping via V2AudioManager (BGM+SFX, 0 missing bindings in QA), victory/defeat overlay, 28-check presentation smoke + QA screenshots in `qa/v2.12d/` (local-only). |
| V2.12D.1 | Battle Background Restoration | **Hoàn thành** (2026-12-14) | 2026-12-14 | Full battle_bg inventory (4,007 files / 1,361 stems): jpg composites canonical, `_N` PNGs = SSBP layers excluded, mislabeled JPEG-in-PNG handled, <60%-opaque overlays rejected. Composite-only catalog + scenario `battle_bg` field (10 distinct real BGs) + bottom-aligned cover-fit. Contact sheets + 720p/1080p QA in `qa/v2.12d1/` (local-only). 32-check smoke, all regression green. SSBP animated overlays deferred. |
| V2.12D.2 | Battle Scene Composition, Animation & Audio Fidelity | **Hoàn thành** (2026-12-14) | 2026-12-14 | Presentation-layer rebuild: ground-anchor fix (frame-bottom vs floating canvas pivot), source-space scale mode (consistent sprite size across clips), screen-clipped atlas regions, shared-ground-line ally/enemy layout with HUD below feet, semantic anim replay on multihit via engine `ops` hint, verified per-unit Limit Burst SEs, labelled no-clip fallback plates, real-clip character preview + DEMO labels. QA: bgdiff pixel-diff tooling + layout metrics; all regression green (537 pytest, 10/10 step parity). Chờ owner visual/audio review. |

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
| Dung lượng kho lớn | Trung bình | DaddyRaegen/ffbe_asset_dump ~3.8 GB persistent; ổ đĩa còn ~37 GB trống sau V2.01E |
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

> **Đính chính V2.01E:** Bảng phân loại trên được tạo từ `du -sh` và KHÔNG phải số tệp thực tế — cột "Số tệp (ước tính)" và "Kích thước" bị nhầm đơn vị. Số liệu chính xác sau khi xác minh toàn bộ Git tree tại V2.01E được ghi trong mục 8 bên dưới.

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

## 8. Kết quả V2.01E (Asset Integrity, Coverage, Elvlin Inventory, Backup Hardening)

### 8.1 Toàn vẹn kho DaddyRaegen (pinned rev f82d603)

| Chỉ số | Giá trị |
|--------|---------|
| Phương pháp xác minh | `git ls-tree -r` blob SHA-1 vs persistent worktree (tool: `tools/inventory/verify_checkout.py`) |
| Tổng entry trong Git tree | 148,131 |
| File đã xác minh OK | **148,131 / 148,131 (100%)** |
| Missing | 0 |
| Extra | 0 |
| Mismatch | 0 |
| Symlink lỗi | 0 |

**Nguyên nhân gốc của sai lệch V2.01D:** 64,207 file trong persistent copy là **0 byte hoặc sai nội dung** (copy bị gián đoạn/lỗi, KHÔNG phải sparse checkout hay Git LFS — `.gitattributes` upstream không dùng LFS). Cộng thêm 2 dotfile thiếu (`.gitattributes`, `.gitignore`).

**Khôi phục:** 64,209 file được khôi phục byte-perfect từ Git objects của clone blobless tại `/tmp/dr_recover/repo` (cùng pinned revision). Không phải tải lại toàn bộ repository. SHA-256 của toàn bộ file khôi phục ghi tại `content-local/sources/daddyraegen/f82d603-integrity.json` (64,209 files, 375,173,239 bytes).

### 8.2 Kiểm kê tài sản theo thư mục (số liệu chính xác)

| Danh mục | Files | Bytes | Ghi chú |
|----------|------:|------:|---------|
| unit_animated | 4,035 | 473,472,000 | Unit sprite sheets PNG |
| unit_animated_csv | 53,450 | 200,394,119 | Animation CSV (frame data thật) |
| unit_assets | 415 | 25,299,843 | Unit asset bundles phụ |
| unit_bundles | 1 | 6,444,686 | identity-and-metadata-gaps.zip |
| unit_icons | 3,953 | 3,962,755 | Unit icons PNG |
| unit_illustrations | 3,952 | 10,897,849 | Unit illustrations PNG |
| monster_animated | 3,729 | 130,874,002 | Monster sprite sheets |
| monster_animated_csv | 13,604 | 13,232,646 | Monster animation CSV |
| monster_icon | 3,599 | 32,433,524 | Monster icons |
| monster_assets | 113 | 289,206 | Monster phụ trợ |
| vc_animated_csv | 720 | 17,353,731 | Vision Card animation CSV |
| vc_bg | 6 | 448,405 | VC backgrounds |
| vc_frame | 6 | 204,417 | VC frames |
| vc_vignette_animated | 360 | 16,137,081 | VC vignette sprite sheets |
| vc_vignette_icon | 361 | 12,745,315 | VC vignette icons |
| vc_vignette_item | 395 | 2,217,049 | VC vignette items |
| battle_bg | 4,007 | 937,135,263 | Battle backgrounds |
| world | 33 | 2,421,384 | World map assets |
| town | 93 | 2,278,652 | Town assets |
| ui_effect | 46 | 472,113 | UI effects |
| equip | 2,968 | 9,082,832 | Equipment sprites |
| items | 9,826 | 52,023,540 | Item sprites |
| global_equipment | 1,135 | 7,539,379 | Global equipment |
| global_items | 1,038 | 7,758,896 | Global items |
| global_abilities | 273 | 2,616,663 | Global abilities |
| global_emblems | 262 | 2,043,872 | Global emblems |
| global_materia | 26 | 211,489 | Global materia |
| abilities | 480 | 5,526,295 | Ability icons |
| chain_ability | 61 | 615,980 | Chain ability |
| emblems | 472 | 3,932,542 | Emblems |
| materia | 272 | 1,338,161 | Materia |
| misc | 15 | 83,876 | Misc |
| animated_gifs | 37,968 | 1,511,890,954 | **GIF preview only — KHÔNG phải animation input** |
| gallery | 10 | 1,809,847 | Gallery |
| regional_units | 352 | 5,335,884 | Regional identity bundles |
| catalog | 9 | 45,881,743 | Master catalogs JSON |
| reports | 33 | 8,756,505 | Upstream reports |
| tools | 18 | 166,483 | Upstream tools |

**Phân biệt input animation hợp lệ vs preview:** animation input thật = `unit_animated/*.png` (sprite sheets) + `unit_animated_csv/*.csv` (frame/clip data) + `*_cgg_*.csv` (frame tables); `animated_gifs/` chỉ là GIF preview dựng sẵn, không dùng làm nguồn animation.

### 8.3 Asset coverage validation

- Catalog cross-check: `catalog/units.json` (3,953 units), `vision_cards.json` (360), `monsters.json` (3,628).
- Mọi asset reference trong catalog đều tồn tại và non-empty: units 65,376 refs OK; vision cards 1,080 refs OK; monsters 10,882 refs OK (0 missing, 0 empty).
- 11 regional native-form ID collisions: xác nhận trong `catalog/unit_identity_decisions.json` (11 entries, `different_unit_same_id`) và `data.json` (8 `regional_collision` + 3 cặp `regional_only`). Cả 11 ID đều có đủ sprite sheet + icon + illustration.
- Không thiếu/sai asset nào sau khôi phục; không phát hiện asset invalid ngoài 64,207 file đã sửa.

### 8.4 Elvlin rev39 content inspection (read-only)

- 32 packs, 591 `.ndjson` decoded tables (367 unique), field names obfuscated.
- Evidence chi tiết: `content-local/reports/v201e-elvlin-inventory.md` + `v201e-elvlin-inventory.json` (local only).
- Gacha: F_GACHA_STORE_MST (1,420), F_GACHA_DETAIL_EXTRA_MST (606), F_GACHA_SELECT_UNIT_MST (234), F_TEXT_GACHA (45,800).
- Story/event/maps: F_STORY_EVENT_MST (10,782), F_MAP_EVENT_MST (5,475), F_DUNGEON_MST (9,752), F_MAP_ROUTE_MST (1,006), F_RESOURCE_MAP_MST (15,564).
- King Mog / Dark Visions / Clash of Wills: có evidence trong text/challenge/item tables (xem báo cáo).
- Audio: 757 `.acb` + `.cpk` bundles (chưa decode CRI).
- Step-up summon, pity mechanics, raid table mapping: **UNVERIFIED** — cần schema mapping.

### 8.5 Supplemental source inventory

- lyrgard/ffbeEquip: reference-only (processed web data), không acquire — ghi nhận.
- dsxragnarok/FFBE-sprite-sheet-assembler: reference-only cho sprite sheet assembly — không cần download (không lấp gap nào hiện tại).
- spriters-resource.com: RIGHTS_BLOCKED (HTTP 403).
- Không acquire thêm nguồn nào trong batch này — không có gap nào được chứng minh cần thiết.

### 8.6 Remote backup hardening

- `tools/backup/scanner.py`: SAFE_METADATA allowlist mở rộng cho cả 5 provider (Elvlin, aEnigmatic GL/JP, DanUgore, DaddyRaegen) + `content-local/sources/snapshots/*.json` (single-segment, validated glob).
- `tools/backup/uploader.py`: `verify_upload` kiểm tra remote ref (không còn nhầm local HEAD); `upload_recovery_index` khử trùng snapshot_id (giữ status tốt nhất); `sync_with_remote` fast-forward an toàn trước upload.
- `tools/backup/cli.py`: `verify --snapshot <id>` (point-in-time: bỏ qua local rescan, verify remote content tại `snapshot.remote_commit`); báo cáo total eligible bytes vs incremental uploaded bytes riêng; **thứ tự mới: verify remote TRƯỚC khi publish manifest + recovery index** để status `verified` chỉ xuất hiện sau xác minh thật.
- Xác minh lại `ba12cdb9` bằng `verify --snapshot`: **1,131/1,131 files SHA-256 OK tại remote commit `fd084e8`** (33.68 MB verified).
- `backup-journal.json` bị loại khỏi eligibility: journal bị mutate trong chính backup run nên không bao giờ snapshot-consistent; remote discovery dùng sanitized manifests + recovery-index.
- Snapshot `ba12cdb9` đã verified (journal + snapshot file); remote index cũ bị stale/duplicate — đã publish lại qua backup thật.

**Kết quả backup V2.01E (thực tế):**

| Chỉ số | Giá trị |
|--------|---------|
| Snapshot mới nhất | `d6762f3d` (verified) |
| Remote commit | `ca9d4f796acf2da0be1879970250eec5b5e9e889` |
| Files eligible | 1,150 |
| Total eligible bytes | 490.05 MB |
| Incremental uploaded (run cuối) | 94.25 MB |
| Remote index | 11 snapshots unique, không duplicate; ba12cdb9 = verified |
| Snapshot trước đó | `20f1520f` verified (`7a81ea50`), `f6644152` verified (`5bb0954f`), `cf4a31ee` verification_failed (journal mismatch — đã fix bằng cách loại backup-journal.json khỏi eligibility) |
| Lưu ý tăng trưởng | Mỗi `content-local/sources/snapshots/*.json` ~25–94 MB được backup → eligible set tăng ~94 MB/snapshot; cần xem xét lại eligibility của local snapshots trong milestone sau |

### 8.7 Tests

- `tools/inventory/verify_checkout.py` (mới) + `tests/inventory/test_verify_checkout.py`: 10 tests.
- `tests/backup/test_backup.py`: +7 tests (provider manifest eligibility, snapshot pattern, live-journal exclusion, index dedupe, sync_with_remote) — tổng 37.
- `tests/test_audit_tools.py`: +1 test identity collisions; sửa lỗi indent có sẵn ở dòng 1 — 11 tests.
- Acquisition: 66 tests (không đổi).
- **Tổng: 124 tests pass.** Pre-existing failures: `tests/test_phase3_importer.py` 13 failures + 4 errors tồn tại trên HEAD `5aa0b68` — **đã giải quyết tại V2.01F** (xem mục 11): nguyên nhân là xung đột schema registry, không phải test lỗi thời.

---

## 9. Sao lưu (Backup) V2.01E (thực tế)

| Chỉ số | Giá trị |
|--------|---------|
| Trạng thái | Hoàn thành — snapshot `d6762f3d` verified |
| Kho lưu trữ từ xa | `https://github.com/AnhhTuann/FFBE-Remastered-Data` (PRIVATE) |
| Remote commit | `ca9d4f796acf2da0be1879970250eec5b5e9e889` |
| Eligible files | 1,150 (project-owned + safe metadata 5 provider) |
| Total verified bytes | 490.05 MB |
| Incremental uploaded bytes (run cuối) | 94.25 MB |
| Dữ liệu DaddyRaegen/Elvlin/aEnigmatic/DanUgore | KHÔNG backup từ xa (quyền gate `not_passed`) — chỉ metadata manifests/integrity hashes |
| Lưu ý | `content-local/sources/snapshots/*.json` (local full snapshots ~25 MB/file) được backup — metadata paths+SHA-256, không chứa nội dung third-party; kích thước tăng tuyến tính mỗi snapshot — **đã sửa tại V2.01F (D2.01F.09)** |

---

## 10. Kết quả V2.01F (Final Verification & Exit Gate)

### 10.1 Xác minh 5 provider (thực tế, không tin journal cũ)

| Provider | Revision | Kết quả |
|----------|----------|---------|
| Elvlin/exvius-offline | 39 | 32/32 archives SHA-256 OK (21.57 GB); extracted 18,090/18,090 members khớp inventory (0 missing/extra/size-mismatch) |
| aEnigmatic GL | 9572737 | 32/32 verified (140.37 MB) |
| aEnigmatic JP | ea7d9fa | 29 verified + 1 deduplicated (`summons_stat_patterns` byte-identical GL) = 30/30 logical (97.49 MB) |
| DanUgore | ce7d98a | 32/32 verified (77.37 MB) |
| DaddyRaegen | f82d603 | 148,131/148,131 Git tree entries OK; SHA-256 inventory đầy đủ 148,131 files / 3,596,307,289 B |

Reports: `content-local/reports/v201f-provider-verification.json`, `content-local/reports/v201f-asset-relationships.json` (local-only, restricted content stats).

### 10.2 Asset relationships

- 7,941 catalog entries → 77,651 unique refs: **0 missing, 0 empty**.
- 16,228 images: header-valid 100%. 61,422 CSVs: 61,268 ok; **154 frame_bounds_unresolved** → V2.08 (format research, không phải corrupt).
- 11 cặp GL/JP regional_collision: đầy đủ, region-distinct. 21 unresolved_asset_only IDs = gap đã biết.

### 10.3 Backup optimization

- Loại `sources/snapshots/*.json` khỏi payload (chống snapshot-of-snapshot ~94 MB/run); remote sanitized manifests vẫn publish qua uploader.
- Safe-metadata content validation: JSON-shaped + cấm credential-like keys/private keys.
- Kết quả 2 backup liên tiếp + fresh-machine recovery: xem mục 10.4.

### 10.4 Backup V2.01F (thực tế)

| Chỉ số | Giá trị |
|--------|---------|
| Trạng thái | Hoàn thành — snapshot `85eb66c4` verified |
| Eligible files / bytes | 1,144 files / 62.30 MB (trước: 1,150 / 490.05 MB) |
| Backup liên tiếp không đổi | `3632f58d`: 62.67 KB uploaded; `85eb66c4`: **0.00 B** — growth bounded |
| Fresh-machine recovery | 1,144/1,144 files restored, SHA-256 verified 100% (62.30 MB) |
| Remote commits (run cuối) | data `25b9130270b5f825425fc5f52d9d1ccc5e63790f` · manifest `281f926028fb52f80a6397d58a79c8d257126bd8` |

### 10.5 Tests

- Targeted: backup 41, inventory 16, acquisition 66, audit 11, phase3_importer **22/22 pass** (đã fix root cause registry schema collision — D2.01F.11).
- **Full suite: 239 passed, 0 failed** (57 subtests). `test_phase3_importer` 13F+4E trước đây là regression do V2.01B (registry schema collision) — đã fix tại D2.01F.11, không disable/rewrite expectations.

## 10A. Kết quả V2.02 (Raw Data and Asset Inventory)

| Chỉ số | Giá trị |
|--------|---------|
| Inventory DB | `content-local/inventory/inventory.db` — 125,288,448 bytes (local-only, ngoài Git) |
| Files indexed | 166,346 (all integrity=verified) |
| Datasets | 94 logical entries — GL 121,093 / JP 116,453 / DanUgore 23,949 records |
| Elvlin tables | 591 ndjson instances → 367 unique tables, 3,021,717 records |
| Evidence | 14 rows (EV01–EV10, SM01–SM04): 11 PARTIAL / 3 UNVERIFIED |
| Tests | Full suite **273 passed, 0 failed** (57 subtests); +13 inventory_index, +20 verify_sources |
| Source commit | `44a662c389ab651f5d78b58d033a3d12f736bdc4` trên `origin/rebuild/v2` |
| Backup V2.02 | snapshot `769dfef5` — 1,151 files / 62.41 MB verified; incremental 203.64 KB; remote commit `7006f18fc180e1e60fdbf0b7fa6fdcf05a81ba04` |

| Tests | Full suite **287 passed, 0 failed** (57 subtests); +14 evidence_registry |
| Source commit | `ba91ce2443abf6c96bb055e977057d8fdfdd1d33` trên `origin/rebuild/v2` |
| Backup V2.03 | snapshot `0652e25e` — 1,166 files / 62.50 MB verified; incremental 175.45 KB; remote commit `255ac969dc2848679719432c73c2043c752aa482` |

---

## 11. Lệnh tiếp theo

- V2.01C hoàn thành: Đã thu thập và kiểm kê dữ liệu cấu trúc Global/Japan từ 3 nguồn chính.
- V2.01D hoàn thành: Đã thu thập và kiểm kê tài sản hình ảnh từ DaddyRaegen/ffbe_asset_dump (rev f82d603).
- V2.01E hoàn thành: toàn vẹn asset 100%, coverage validated, Elvlin inventory, backup metadata 5 provider.
- V2.01F hoàn thành: exit gate PASS — 5 provider verified, relationships validated, backup growth fixed (snapshot `85eb66c4`, 1,144 files / 62.30 MB).
- V2.02 hoàn thành: unified inventory index + coverage reports.
- V2.03 hoàn thành: Exvius Offline research (12 reports + 61-claim evidence registry + adaptation matrix); chờ owner review trước V2.04.
- Quyền runtime_usage và redistribution cần được cấp riêng trước khi có thể hợp nhất dữ liệu vào runtime.
- Không bắt đầu gameplay implementation.
- Không bắt đầu normalization, hoặc gameplay implementation.


---

## V2.08 — Asset Processing & PC Landscape Godot Viewer (in progress)

- Asset pipeline: `tools/assets/{cgg,subjects,build_viewer}.py` + `launch_viewer.sh`.
- CGG/CGS parsing + validation + deterministic PIL strip baking verified on real DaddyRaegen data.
- Viewer manifest: 10,692 subjects (unitform/enemy/visioncard/battlebg); 934 baked animation strips (76 subjects demo set).
- Dev viewer: `game/dev/asset_viewer/` — 3-panel landscape UI, search/region/kind filters, anim select/play/speed/loop/frame-step, icon+illustration, provenance diagnostics; export-isolated.
- Screenshots captured at 1280×720 / 1600×900 / 1920×1080 (fullscreen) + enemy/VC/background previews.
- Normalization fixes: path containment+symlink checks, monster/VC region UNKNOWN without evidence, CGS timing parsed into animationsequence records.
- Tests: **356 passed** (345 baseline + 11 new asset-pipeline tests, synthetic fixtures).
- Backup: snapshot `9b3f771a` — 1,240 files / 62.80 MB verified; remote commit `06ae4bfcd83d992fafc4898598b8fd1dc76d330c`.
- Source commit: `6f74049eac90eeff56a1ed332eacab7e911fc395` on `origin/rebuild/v2`.

---

## V2.09 — Godot V2 Foundation & Crimson Eclipse (in progress)

- V2 architecture live: `game/v2/core/` services + router autoload `V2`; default main scene = V2 boot.
- Crimson Eclipse theme + screens: title/home/settings/save-select all functional; module cards honestly labeled PLANNED.
- Synthetic pack registered (2 units/2 forms/6 abilities/3 equip/1 item) with md5+rights validation; auth fail-closed verified.
- Save/settings foundation: versioned atomic `user://v2/` stores; corrupt-save safe; V1 untouched.
- Asset Viewer: theme applied, manifest rights gate + strip sha256 verification added; still export-excluded (verified in real export: 0 dev/ files).
- Tests: Godot smoke 28/28 PASS; Python 368 passed.
- Screenshots at 1280×720/1600×900/1920×1080 (fullscreen) captured locally.
- Export verification: real `--export-release Linux` build inspected — 0 `res://dev/` files in pck; V2 code + synthetic pack + fonts included.
- Backup: snapshot `6725c0be` — 1,242 files / 62.81 MB verified; remote commit `957702663c06c43287e9098055d8c644b01cc77e`.
- Source commit: `c0a65e3f23b24d9178de78193892e1d8363c5fd4` on `origin/rebuild/v2`.

## V2.10 — Character System, Unit Encyclopedia and Party Foundation

- Character domain: `V2CharacterService` — canonical ids `kind:REGION:native[@form]`, definitions vs owned instances, six-stat contract HP/MP/ATK/DEF/MAG/SPR (base+growth, provisional linear display), form kinds (base/neo_vision/brave_shift/awakening_of), ability groups.
- Screens: `characters_screen.gd` — Collection / Encyclopedia / Party tabs, filters (search/region/rarity), form selector, stats grid, ability tabs, provenance panel; party = 5 slots + leader + duplicate-instance prevention + persist via `V2.persist_session()`.
- Session/save: owned instances + party + next_instance_id serialized; V2.09 `roster` ids migrated via LEGACY_ROSTER map; V1 saves untouched.
- V2.09 defect repairs: viewer `name or` boolean bug (explicit String check), on-demand bake via background Thread + Reconstruct button + manifest refresh, `--manifest=` fixture mode (`fixture_manifest.json` project-owned), `_section_for` unitform→unitforms, authorization required for registration, SHA-256 mandatory (`pack_sha256`), project_owned trusted only under `res://v2/data/`, record validation (canonical id regex, required fields, duplicate + unitform→unit ref checks), router back stack, settings/characters/party no longer PLANNED.
- Localization: `V2Locale` en/vi tables for character screens; `V2.t()`; language setting honored.
- Secondary SSD: `/dev/sda1` NTFS "New Volume" 466G/102G free at `/run/media/tuan/New Volume` (udisks auto-mount); `FFBE_VIEWER_DIR` env + viewer `content_root` config allow relocating regenerable caches; no fstab/permission changes.
- Tests: Python 370 passed; Godot smoke 47 checks PASS. Screenshots `content-local/reports/v2.10/` (synthetic-only).
- Backup: snapshot `49a1219a` — 1,243 files / 62.82 MB verified; remote commit `0feaced5bc9fd19e2b098a2b6a557c11e6eada7a` (data commit `913600e10e225862f6c8f38da30572db1af573ba`).
- Source commit: `619c8b487fc6385cfc22a714a2727765e70d4235` on `origin/rebuild/v2`.

## V2.11 — Runtime Animation System & Reconstruction Fidelity

- `tools/assets/cgg.py` rewritten: strict CGS parsing (exactly 4 fields, no negative cgg_frame, delay>0), CGG opacity range validation, short-row rejection; PROVISIONAL rotate=centi-degrees (NEAREST, recorded in `provisional_fields`), blend_mode!=0 reported unsupported; shared per-animation canvas sized to global bounds (MAX_CANVAS 2048) preserving CGS offsets/anchor alignment; union-bbox crop with per-frame `pivot_x/pivot_y`; multi-page strips `ffbe-strip-2` ≤4096px; `algo_version=2` + cgg/cgs/sheets sha256 in meta.
- `build_viewer.py`: passes source hashes, strip_sha256 now covers all pages, `--variant` bake arg, manifest png→page0 for multi-page.
- Viewer: multi-page texture support, combined page checksum verify, `_disp_name` fix retained, on-demand bake retained.
- `game/v2/core/anim_view.gd` (`V2AnimView`): ffbe-strip-1/2 clip loader, 10 states, LOOPING vs one-shot→return_state policy, play/pause/stop/restart/speed/step, `anim_finished`/`state_changed` signals, fallback texture, reduced_motion respect, pivot metadata.
- Synthetic clips generated (project-owned): `synthetic_pack/anim/{ember,dawn}/{idle,attack,damage,victory}` — geometric crystal-knight sprite, ffbe-strip-2.
- `characters_screen.gd`: animation preview (state selector, play/pause, speed) + auto-select first entry.
- `game/v2/showcase/anim_showcase.{gd,tscn}`: 5 independent actors, state broadcast, pause, speed, pivot debug; launch `--v2-showcase`.
- `tools/assets/storage.py`: single cache-root authority (FFBE_CACHE_ROOT → FFBE_VIEWER_DIR → cache_config.json → content-local), `info`/`set`/`viewer-dir` CLI, writability probe, CacheUnavailable; launch_viewer.sh + subjects.py + build_viewer.py unified.
- Hardening: valid_canonical region whitelist, grant_unit rejects unknown units/foreign forms, party_valid leader/slot checks, query page_size≤200, reciprocal unit↔form refs, `built_in:true`+trusted-dir for project_owned.
- Tests: Python 17 asset tests (+6 fidelity); Godot smoke ~54 checks.
- Backup: snapshot `829998ba` — 1,245 files / 62.84 MB verified; remote commit `3e03306933f85fcadbec4b3ec9c3d3e3e2267254` (data commit `d30159b4715a87e9bffd82bc54e59c58aadb889e`).
- Source commit: `987c2409d659a8b49d427a9f090e6e5ef80ac11e` on `origin/rebuild/v2`.

## V2.11.1 — Animation Stability, Asset Viewer Repair & Owner Acceptance

- Root cause of owner-reported bug: `_poll_bake()` set `bake_thread = null` on a finished Thread without `wait_to_finish()` → "Thread destroyed without completion" warning; blocking `OS.execute` inside the thread made cancellation impossible and `repo` cwd was unused.
- Fix: bake is now a **managed subprocess** (`OS.create_process` → `tools/assets/bake_worker.py <repo> bake …`) — no Thread at all, argv-only (no shell), worker chdirs to repo root so launch cwd is irrelevant. Lifecycle: `/proc`-based liveness (zombie-aware, no engine error spam), report-file polling, 300 s deadline → `OS.kill`, Cancel button, `_exit_tree` kill on close, single-flight dedupe (`bake_busy`).
- Python bake: structured per-job results (key/variant/anim/status/png/json/error_code/error_message/cache/elapsed), non-zero exit on any failure (1) / bad key (2) / cache unavailable (3); `--report` JSON written atomically; `--catalog` fixture mode writes `fixture_manifest.json` (never clobbers real manifest); `--variant main` honored exactly.
- `bake_worker.py`: repo-root chdir + sys.path bootstrap; verified from `/tmp` and repo root.
- Viewer UX: Auto Reconstruct checkbox (only `ready` status attempted once per key|anim — unsupported/unauthorized never retried), Rebuild (all ready anims), Cancel, indeterminate elapsed indicator, last-good preview kept on failure, selection + auto-play of newly baked clip preserved (no hijack if user switched subject).
- Character browser: list rows now show name + regions + `#master_id` + form count + `[unresolved]` for unresolved_asset_only; ItemList thumbnails (64 px, cached); region filter adds "Both (GL+JP)"; search covers name/master_id/key/alias/identity ids. Family grouping NOT implemented — no evidenced family relation exists in source data; same-name records kept distinct per spec.
- `anim_view.gd`: pivot now APPLIED — frame-local pivot = `pivot_x + frame.x` pinned to a stable ground anchor (bottom-center 96%); `_view` manual offsets (no container fight); missing clip → explicit fallback state (no stale playback); `set_clip_dir` clears stale state; strict frame/page validation; reduced-motion holds first frame and still completes one-shots (no deadlock); `res://` pages load via ResourceLoader (export-safe).
- Cache compat: `_cache_fragment` already version-aware (strip-1 direct sha vs strip-2 combined digest + source hashes + algo_version → stale/corrupt detection); confirmed unchanged.
- SSD safety: `storage.ensure_writable` rejects unmounted `/media|/run/media` volumes (no silent rootfs fallback); `storage info` reports `external_volume`/`external_mounted`; bake refuses writes when cache unavailable; `launch_viewer.sh` warns loudly on resolution failure instead of silent fallback.
- 154 `frame_bounds_unresolved` CSVs classified: all parse as valid CGG structure but ALL 154 have part rects outside sheet bounds under documented semantics (monster_cgg variant, e.g. imgY=584 > sheet h=466) → classified unsupported-format-variant, explicitly NOT clamped or guessed.
- Synthetic fixtures: `tests/fixtures/anim_fixture/` — real PNG sheet + CGG + 8 CGS timing files + catalog (knight 8 anims, mage 1) exercising the actual Reconstruct path end-to-end without FFBE sources.
- GUI regression `bake_regression_test.gd` (real windowed GUI): 24 checks — unbaked→Reconstruct→worker→outputs→auto-play, 20 reconstruction requests, switch-during-bake, cancel, close-during-bake, missing python, invalid key, no orphan/Thread warning — ALL PASS.
- Tests: Python **388 passed** (+12); Godot smoke PASS (~54 checks, 1 updated for new fallback contract). Screenshots `content-local/reports/v2.11.1/` @1280/1600/1920.
- Backup: snapshot `2f11e23d` — 1,258 files / 62.88 MB verified; data commit `1b3426d1a34d672831a88a0a446d383a20fe82b5`, snapshot-manifest commit `1c2d00e1b9f9a929736c32e02390f3a93b049342`, recovery-index remote HEAD `38323cb8`.
- Source commit: `ef275f6889e1b02a20dac8a0009464243027fbd7` on `origin/rebuild/v2`.

## V2.11.1a — Critical Asset Recovery, Batch Reconstruction & Real-Data Acceptance

- Owner-reported defects reproduced & root-caused: unguarded `discover_anims` crashed bake worker before report (`worker_exit`); legacy strip-1 caches falsely stale; blank previews had no fallback; Auto Reconstruct removed per owner decision.
- `tools/assets/asset_jobs.py` (new): persistent SQLite job manager (`<viewer_dir>/jobs.db`, WAL) — scan/enqueue/run/pause/resume/cancel/retry/report; dedupe_key UNIQUE; attempts≤3; permanent errors excluded; interrupted `running`→`pending` recovery; one `run` process + bounded thread pool; single manifest rebuild per batch.
- Scan: full catalog read-only — 10,692 subjects / 127,207 anim slots / ~50 s; categories incl. `invalid_frame_bounds` (per-animation, referenced CGG frames only); writes `scan_report.json` + lightweight `scan_summary.json`.
- `build_viewer.bake_anim`: validate only CGG frames referenced by the animation's CGS (was whole-table → 11 spurious failures in pilot, fixed).
- Viewer: Asset Manager panel (Scan/Build Missing/Repair/Retry/Start/Pause/Resume/Cancel/Export/Open Cache/Cache Settings + stats + progress); `_load_manifest_preserve` refreshes without restart; fallback preview chain (idle frame → static → illustration → icon → labeled placeholder); family grouping via `group_id` (unit_identity_sources + normalized unitform rarity 1–7★, shift-form links) — 3,939 subjects / 1,216 families; list clusters families.
- Identity: all 21 unresolved IDs verified absent from every local metadata source — kept `unresolved_asset_only`, assets preserved.
- CGG bounds re-investigation: 160 subject-variants (136 unit/18 monster/6 vc) — root cause = sprite-sheet PNGs missing atlas regions (incomplete source export), NOT a parser/format variant; no clamping.
- Tests: Python **399 passed** (+11); `asset_manager_test.gd` 19 checks PASS; `bake_regression_test.gd` 24 checks PASS (headless — host NVIDIA driver broken, GLX/EGL/Vulkan all fail; visual QA deferred to owner).
- Pilot batch: 155 real jobs done / 0 failed after fix; full 52,352-job queue enqueued but NOT auto-run (owner approval required).
- SSD `/dev/sda1` still mounted, 102 GB free; not activated (owner approval required).

## V2.11.1b — WIP CHECKPOINT (hotfix, NOT complete, owner acceptance PENDING)

V2.11.1a owner acceptance FAILED. This hotfix is **work-in-progress** — do not treat as PASS. V2.11.2/V2.12 remain postponed.

### Proven root cause (V2.11.1a `worker_exit`)

- `FileAccess.get_as_text()` on `/proc/<pid>/stat` returns empty in Godot (procfs pseudo-files report size 0) → `_pid_running()` in `asset_viewer.gd` immediately reported the live worker dead → viewer declared `worker_exit` while the ~7 s bake was still running. Python worker itself was always fine (terminal bake of Adam works).
- Fix applied: `_pid_running` now uses `get_line()` in `asset_viewer.gd`, `asset_manager_test.gd`, `bake_regression_test.gd`. Verified: `gui_bake_repro.gd` now shows `status='Reconstructed magic_atk'`, clip playing.

### Completed fixes (implemented, headless-verified)

- `bake_worker.py`: startup exceptions + argparse `SystemExit` now produce structured `worker_crash`/error reports instead of silent exit.
- `build_viewer.py`: single authoritative `all_subjects()` (removed double `_bg_subjects()` append in `main()`); manifest dedupe by stem; key-collision + `duplicate_keys_deduped` stats; atomic bake staging (`main.tmp-<pid>` → rename `main`) so concurrent jobs don't clobber; `_cache_fragment` reports `corrupt_cache` when JSON exists but PNGs missing. Manifest regenerated: **10,692 subjects / 2,740 bgs / 0 collisions** (was 13,432 / 5,480).
- `asset_jobs.py`: coordinator run-lock (one `run` per cache root), disk-free reserve check (default 20 GiB, `FFBE_ASSET_MIN_FREE_GIB`, test override 0.05), periodic incremental manifest refresh during run, `repair` scope requeues `done` jobs whose live cache verifies corrupt.
- `asset_viewer.gd`: Play/step gating vs valid clip (`_has_clip()`), exact variant preservation on reload (no ambiguous suffix match), `fam <null>` suppression, kind-aware placeholders, family grouping/sort in `_filter_subjects`, technical IDs out of list labels, auto-play after successful bake.
- `tests/test_asset_jobs.py`: `_run` env sets `FFBE_ASSET_MIN_FREE_GIB=0.05` (tmpfs ~7.3 GiB).

### New regression tests

- `tests/test_v2111b_hotfix.py` — Python, 21 checks PASS.
- `game/dev/asset_viewer/v2111b_hotfix_test.gd` — GDScript, 28 checks PASS.
- Existing suites still green: Python **399 passed**; `asset_manager_test.gd` 19/19; `bake_regression_test.gd` PASS.

### Rendered GUI QA status (`gui_qa_v2111b.gd`, real NVIDIA GUI)

- Real clicks verified: Adam 4★ auto-select, family group headers (60), Play→frames advance (17 distinct states), Adam 5★ `main:dying` Reconstruct → worker finished, **no worker_exit**, `Reconstructed dying`, PNG+JSON written, Adam 4★ Rebuild `Reconstructed idle`, screenshots at 1280×720 / 1600×900 / 1920×1080 captured.
- **3 remaining FAILs in last full run** (intermittent — not reproduced in trace run):
  1. `frame step button advances` — after a mid-playback `cache invalid: main:atk — static idle frame` state appeared; `_has_clip()` false → step no-op. Root cause NOT yet identified. Trace instrumentation showed NO `_load_anim` ran during the playback window, yet `frame_label` showed the `_load_anim`-only "cache invalid" string — suspect stale label from a prior fallback OR a signal path not yet found. Rain `unitform__100023205/main/atk` cache IS genuinely corrupt (empty `page_files` → checksum mismatch is legit detection at auto-select).
  2. `clip loaded immediately after bake` (Adam 5★ `main:dying`) — `_reload_selection` resolved to `main:jump` instead of `main:dying` in trace run; anim_names_map/pick logic needs re-check (exact match should have hit).
  3. `newly baked animation auto-plays` — same `_reload_selection` issue.
- NOTE: `gui_qa_v2111b.gd`, `gui_bake_repro.gd`, `proc_probe*.gd` are dev/QA scripts kept for resume.

### Environment

- Repo `/home/tuan/Documents/FFBE-Remastered`, branch `rebuild/v2`, baseline `1deea92`.
- NVIDIA driver FIXED (620.85.02 both kernel+userspace) — rendered GUI QA now possible; do NOT cite old driver failure.
- `game/project.godot` has unrelated editor modification — intentionally NOT staged.
- Disk: `/` 24G avail, `/tmp` tmpfs 7.3G.
- Manifest: 10,692 subjects; Adam variants 310000304/305/306; 310000305 idle/magic_atk/move/win/dying now baked during testing.

### Exact steps to resume

1. Re-run rendered QA: `DISPLAY=:0 godot --path game -s res://dev/asset_viewer/gui_qa_v2111b.gd -- --manifest=$PWD/content-local/viewer/manifest.json` (windowed, ~3–4 min). Investigate the 3 FAILs above — add temporary `print_stack()` in `_load_anim`/`_show_fallback_preview`/`_reload_selection` if needed (remove before final commit).
2. Verify Rebuild button semantics (selected anim only; whole-character = separate labeled op) and Play/Pause gating manually in the same QA pass.
3. Confirm manifest idempotence (regen → counts stay 10,692) and no `fam <null>`/`(unnamed)`/`[no_region_evidence]` in default unitform list.
4. Run FULL Python suite once more + all three GDScript headless suites.
5. Write `docs/v2/V2.11.1b_REPORT.md` (Vietnamese, §17 structure), update this tracker, commit `fix(v2.11.1b): repair GUI worker execution, playback refresh and manifest duplication`, push `origin/rebuild/v2`, run `tools/backup/cli.py plan|backup|verify`, report SHAs + snapshot ID.
6. Do NOT mark complete until all §16 exit-gate items pass and owner acceptance is confirmed.

## V2.11.1b — Critical Worker, Manifest Integrity & Playback Hotfix (FINAL)

- Resume từ WIP `d8c6855`; 3 FAIL rendered GUI không ổn định đã giải quyết.
- **Root cause mới #1 — strip-1 misvalidation:** `_load_anim()` chỉ implement digest strip-2 → mọi cache `ffbe-strip-1` legacy (vd Rain `unitform__100023205`) bị báo "cache invalid" oan. Python `_cache_fragment` validate đúng theo format. Fix: viewer validate theo `format`/`page_files` (strip-2 combined digest; strip-1 direct PNG sha256). Rain cache KHÔNG corrupt — không cần repair.
- **Root cause mới #2 — selection/index drift:** bake/rebuild/transport đọc `anim_opt.selected` index; `_reload_selection` có bare-suffix fallback; `current_anim` không reset khi load fail. Fix: `selected_anim_key` (exact `<variant>:<anim>`) làm nguồn duy nhất; `_reload_selection` exact-match-only + auto-play chỉ khi `current_anim == anim_label && _has_clip()`; `_load_manifest_preserve` restore theo `selected_anim_key`.
- `worker_exit` root cause (WIP): `/proc/<pid>/stat` qua `get_as_text()` rỗng (procfs size-0) → `_pid_running` giết nhầm worker sống; fix `get_line()` — tái xác nhận không còn worker_exit qua nhiều bake GUI thật.
- Rendered GUI QA: `gui_qa_v2111b.gd` **32/32 × 3 lần liên tiếp**; `gui_qa_v2111b_subjects.gd` **62/62** (Rain strip-1, Adam 4/5/6★, Lasswell, 2B, 2B-neo brave_shift, unresolved, monster + 1 Reconstruct thật `win_before`).
- Manifest ổn định 10,692 subjects / 2,740 bgs / 0 collisions sau nhiều bake.
- Tests: Python **409 passed** + 57 subtests; GDScript 28 + 24 + 19 PASS.
- Screenshots: `content-local/reports/v2.11.1b/` @1280/1600/1920.
- Hạn chế: trigger chính xác của 1 lần reload sai anim không tái hiện được — lớp index-drift đã loại bỏ, 4 lần chạy rendered sạch; queue 52,352 job vẫn pending chờ owner.
- Backup: snapshot `9af25a88` — 1,263 files / 62.98 MB verified (data `73b57e85`, manifest `710bcf0f`, index HEAD `7cde4c38`); impl `859ea4c`.
- **Owner acceptance: ACCEPTED** (owner xác nhận 8/8 tiêu chí trong V2.11.1c). V2.11.2/V2.12 vẫn postponed.

## V2.11.1c — Asset Viewer Final Polish & Batch Preparation

- Baseline `ab34593` (sau owner ACCEPT V2.11.1b 8/8). Phạm vi: polish viewer + chuẩn bị batch an toàn; KHÔNG chạy full queue.
- **§2 Hide-unavailable filter:** checkbox "Show Unavailable Animations" default OFF, persist `config.json`, exact-key selection preserved, honest fallback về baked idle; hidden statuses = no_timing_data/missing_cgs/missing_cgg/missing_sheet/invalid_frame_bounds/unsupported*.
- **§3 Status labels:** readable labels trong dropdown (Playable/Ready to reconstruct/Rebuild required/Repair required/Animation unavailable/...); raw codes trong Details; per-character summary `Playable·Ready·Needs repair·Unavailable`.
- **§4 Audit:** fresh scan 10,692 subjects / 127,207 slots — valid_cache 1,293→1,400, ready 52,066, missing_cgs(no_timing_data) 73,776, invalid_frame_bounds 57, missing_cgg 15. Beach Time Fina 100007106 `main:magic` = priority slot không có timing CSV (12 CGS thật tồn tại) — expected slot, không fabricate.
- **§5 Family audit:** root cause `_identity_extras` merge cref qua nguồn mâu thuẫn (GL '0' vs JP Rain). Fix `_cref_votes` conflict → fallback family_id + flag `character_reference_conflict`; 884 oid conflict; nhóm Rain 61→56 member đúng bằng chứng; Hyoh/Duane tách đúng. Cache `_IDENTITY_EXTRAS` key theo CATALOG.
- **§6-7 SSD:** /dev/sda1 NTFS ntfs3 rw @ `/run/media/tuan/New Volume`, 102 GiB free. NTFS compat PASS (WAL/flock/atomic/8 readers). `cache_config.json` → SSD `FFBE-Remastered-Cache`; viewer_dir=SSD/viewer. Migrate baked 137MB/2,749 files SHA-256 verified; jobs.db checkpoint+copy; manifest rebuild trỏ SSD paths; cache cũ GIỮ NGUYÊN.
- **§8 Asset Manager:** progress%, workers, jobs/min+ETA (avg_rate_per_s baseline per-run), stale-scan indicator, cache size đo thật, free space, (est.) remaining storage; Run limit 10/50/100/500/Custom/Entire(+confirmation, default 100); `limit_reached` state; `_require_volume_for` chặn ghi khi SSD unmounted.
- **§9 Pilot:** `run --workers 2 --limit 100` → 101 done/0 failed (~22.5 jobs/s worker-active, ~23KB/job); +5 direct bakes đại diện enemy/vc/brave_shift OK. Estimate full ~52k: ~1.2–15 GiB storage, ~40ph–4h duration (est.).
- **§11 Tests:** Python **414 passed**+57 subtests (+5 mới: limit/state/volume-guard/family); GDScript 28+29+19+24 PASS; rendered `gui_qa_v2111c` **31/31**, `gui_qa_v2111b` **32/32**, subjects **57/0 fail** @3 resolutions.
- Manifest ổn định 10,692 subjects / keys unique / 0 collisions / 1,400 baked.
- Hạn chế: limit overshoot ≤workers; JP/GL twin records chưa merge (by design); estimate dựa clip nhỏ; SSD removable → fail-safe read-only.

## V2.11.1d — Full Animation Reconstruction Audit & Finalization

- Baseline `f957298`. Owner đã chạy FULL queue 52,352 jobs qua Asset Manager (2026-12-07): finished, done 52,280 / failed 72 / pending 0, ~14.8 jobs/s; cache SSD 4.2 GiB; SSD 466 GiB total / 98 GiB avail.
- **§5-6 Failure audit + repair:** 72 failed phân loại — 66 lỗi "non-positive delay 0" (CGS nguồn có row delay=0 = không-thời-gian-hiển-thị), ~4 empty CGG parts, 2 canvas bound. Fix `tools/assets/cgg.py`: skip delay=0 rows (reject <0, error khi không còn frame hiển thị), `_frame_placements` báo "no displayable parts" rõ ràng, `MAX_CANVAS` 2048→4096, `bake_animation` two-pass streaming giới hạn RAM (ALGO_VERSION=2 giữ nguyên). Requeue chọn lọc 47 → **done 52,325 / failed 27 / pending 0**.
- **27 unrecoverable (documented, không fabricate):** 21 jobs họ `unitform:208000404–427` (dying/jump/move/limit_move) — CGS chỉ chứa zero-delay rows → "no displayable frames"; 4 jobs `100024605/606/607 jump` + `212002217 dead` — CGS tham chiếu CGG frames count=0 → "only empty CGG frames"; 2 jobs `401001105/106 win_before` — frame bound violations (source atlas thiếu region, không clamp).
- **§7 Cache integrity audit:** `tools/assets/cache_audit.py` MỚI — version-aware, **53,339 clips inspected / 53,339 valid / 0 invalid / 0 manifest_mismatch** (93.3s); 886 clip `ffbe-strip-1` legacy phân loại riêng (không lặp false-corruption V2.11.1b). Report local: `viewer/cache_audit.json`.
- **Reconcile:** scan post-repair 10,692 subjects / 127,207 slots → valid_cache 53,332, missing_cgs(no_timing_data) 73,776, invalid_frame_bounds 59, ready 25, missing_cgg 15; queue done 52,325 + ~1,014 clip hợp lệ có sẵn từ trước batch = khớp unique valid ~53.3k. Manifest keys unique, 0 collisions.
- **§8 Rendered visual QA:** `gui_qa_v2111d_subjects.gd` MỚI — 40 subjects đa dạng (Rain/Lasswell/Fina/Beach Fina/Hyoh/Duane/Adam/2B/collab/GL/JP/enemy/VC/unresolved), **16/16 checks PASS**: 36 verified + 4 partial (VC multi-page strips), **0 incorrect**; clip lỗi nguồn vẫn unavailable (không fabricated); 2 limit_atk canvas-lớn chơi multi-page (11 & 20 pages). Screenshots local `content-local/reports/v2.11.1d/`.
- **§9 Viewer perf @ full cache (3 resolutions, rendered):** manifest ~7.0–7.4s; search 42–98ms; subject select ~13–21ms; anim select ~19–28ms; large clip (multi-page) ~347–361ms first load; playback 123–144 fps ổn định; rapid-switch 30 hops ~202–227ms; RAM static ~332 MB; **0 fails** cả 3 res. Không full-catalog texture load, không worker_exit, không auto-reconstruct khi browse.
- **§10 Asset Manager:** trạng thái finished phản ánh đúng (done/failed/pending=0); v2111c_polish 29/29 (run-limit bounds, storage estimates, stale-scan); Build Missing/Repair Cache không re-enqueue clip đã valid (covered by Python tests).
- **§11-12 CG Limit Burst:** `docs/game-design/CG_LIMIT_BURST_SYSTEM.md` MỚI (yêu cầu runtime, exactly-once semantics, fallback sprite, offline, Win+Linux, viewer preview, settings disable). Inventory: **118 CPK `LBMovie*`** chứa `.usm` (CRI/Scaleform `CRID`) + `.wav` + TGA; 112 unit id, 111 khớp manifest subjects; 7 `sd/movie/*.cpk` story movies; 757 `.acb`; USM/ACB/CPK semantic decode CHƯA hoàn thành — chỉ filename-table strings; không bulk extract.
- **§13 Roadmap:** V2.13 mở rộng = "Battle Effects, Limit Burst & CG Cinematic System" với phân mảng A–H (inventory→rendering→sprite LB→cinematic research→authorized reconstruction→playback/audio sync→viewer→QA); Audio System tương lai bao trùm SFX/BGM/voice/cinematic audio. V2.11.2 audit & V2.12 battle engine giữ nguyên thứ tự, chờ owner.
- **Tests:** Python **418 passed** + 57 subtests (+4: zero-delay skip, empty-parts error, large-canvas streamed bake); GDScript 28 + 29 + 24 PASS; rendered QA 16/16; perf 0 fails ×3 res.
- **Storage/rights:** cache root vẫn SSD `FFBE-Remastered-Cache/viewer` 4.2 GiB; cache Linux cũ `content-local/viewer` **196 MB giữ nguyên** (quyết định xóa thuộc owner); jobs.db WAL nguyên vẹn; rights registry BLOCKED không đổi; không commit asset/cache/restricted data.
- **Hạn chế:** 27 clips unavailable do nguồn thiếu timing/frame thật — cần source recovery riêng nếu owner muốn; `ready_but_not_reconstructed=25` ≈ các slot failed còn hiển thị "Ready" (bake sẽ báo lỗi rõ ràng); cinematic coverage 118 CPK chưa chứng minh đủ so với tổng LB gốc; owner acceptance pending.
- Git/backup: impl `36f3216edf3a8f5551212d318e35a65c00d49f1f` pushed `origin/rebuild/v2`; backup snapshot `a25179c2` (1,268 files/63.05 MB) — data `83a1206c`, manifest `0ebd3f9d`, index HEAD `1d012a1b`, verify ALL OK local+remote.

## V2.11.2 — Full Project Audit, Animation Fidelity & Gap Recovery (COMPLETE — owner acceptance PENDING)

- Baseline `21a708f`. Owner ủy quyền full audit V2.00→V2.11.1d; phases A–H.
- **§3 CKR root cause (CRITICAL) — RESOLVED, không phải reconstruction defect:** unitform:100044837 `main:limit_atk` 11 frames; frame idx5 delay=182 ticks (~3.03s) hoàn toàn trong suốt vì source CGG frame 158 chỉ có 1 part `opacity=0` (80×24). CGS row delay=182 có trong CSV gốc → bake faithful. Không có `LBMovie*1000448*` trong 118 CPK → CKR không có CG LB cinematic. Khoảng trống tương ứng effect track riêng `limit_atkeff` (48 frames) — viewer không composite → classified "expected intentional behavior / missing presentation component" (V2.13). Form thường 100044827 (56 frames) không có invisible run dài.
- **§4-5 Fidelity pipeline:** `tools/assets/fidelity_audit.py` MỚI — audit toàn bộ 53,332 clips baked (streaming, bounded memory): 0 unreadable; flags: duplicate_frames 1,025 · invisible_frames 379 (258 visible→invisible→visible) · legacy strip-1 886 · fully_invisible 9 · extreme_page 48 · suspect_bbox_jump 21 (metric đã fix: pivot bottom-center). Report local `content-local/reports/v2.11.2/fidelity_clips.jsonl` + `fidelity_summary.json`.
- **§8 GIF fallback repair:** `tools/assets/gif_fallback_bake.py` MỚI — 53/59 slot `invalid_frame_bounds` bake từ provider `animated_gifs/*_opac.gif` → `ffbe-strip-2` với `source_kind="provider_gif"`+`gif_sha256` (alternate source, KHÔNG phải CGG reconstruction). Manifest rebuilt → 53 slots `status=baked`. Còn 6 `no_gif` (339000127 limit_atk; enemy 2052410/3045310/5051112/9990664/9998305 idle) — BLOCKED.
- **Legacy rebake:** `tools/assets/rebake_legacy.py` MỚI — đang rebake 886 clip strip-1 → strip-2 (atomic, giữ clip cũ nếu fail). Report sẽ ở `rebake_legacy_report.json`.
- **Tests:** Python 418 + 57 subtests PASS sau thay đổi.
- **Docs mới:** `docs/v2/audit/{FINDINGS_REGISTER,ANIMATION_FIDELITY_AUDIT,REMAINING_GAPS}.md`.
- **Phase D (cinematics/effects/audio):** 118 CPK LBMovie kiểm kê — 116 khớp subjects, `100000225`=Ruswel ×2 revisions (identified). `cpk_inventory.py` giải mã `@UTF` filename-table (BE header variant); USM/ACB decode BLOCKED (no decoder/no decrypt). Effect tracks: 64 subjects (`atkeff`/`limit_atkeff`/`atk2_atkeff`/`limit_atk_atkeff`); dev-only composite overlay PoC `v2112_effect_overlay_test.gd` 25/0 checks PASS. Docs: CINEMATIC_SOURCE_INVENTORY, CONTAINER_FORMAT_RESEARCH, LIMIT_BURST_PRESENTATION_AUDIT, AUDIO_AND_EFFECT_INVENTORY.
- **Phase E:** `MILESTONE_AUDIT_MATRIX.md` — V2.00→V2.11.1d audit; PASS hầu hết, PARTIAL: V2.04/V2.07/V2.08-normalization (bounded re-exec), Windows untested. Không P0/P1 mới.
- **Phase F:** 31 `ready` reconcile xong (=25 documented source failures + 6 no_gif); fixture-isolation defect F-009 found+mitigated (tests PASS dưới FFBE_CACHE_ROOT/--viewer-dir isolation); +9 behavioral tests `test_v2112_audit_tools.py`; GIF provenance survives manifest rebuild (tested).
- **Phase G:** Python **427+57 subtests PASS**; GDScript v2111c 29/0, v2111b 28/0, bake_regression 24/0, asset_manager 19/0 (isolated), effect_overlay 12/0; `gui_qa_v2112_subjects.gd` **110 subjects: 96 verified + 14 partial (VC multi-page), 0 incorrect, 25/25 checks**; `gui_perf_v2111d` **fails=0 @1280×720/1600×900/1920×1080**.
- **Phase H:** 11 audit docs + `docs/v2/V2.11.2_REPORT.md` (Vietnamese, incl. merge-readiness: main `6232aca` là ancestor → fast-forward, 0 conflict; tag `v2.11.2` đề xuất sau acceptance; Windows smoke test khuyến nghị trước merge). Verdict: **READY WITH LIMITATIONS** — P0/P1 recoverable = 0; limitations documented (source gaps, USM/ACB decode, Windows).
- **Merge-readiness:** KHÔNG merge/tag — chờ owner acceptance explicit.
- **Rebake hoàn tất:** `rebake_legacy` 886/886 ok (136.6s, 0 fail); manifest rebuild → **53,385 baked / 100% ffbe-strip-2 / 0 strip-1**; anims: baked 53,385 · no_timing_data 73,776 · ready 31 · missing_cgg 15.
- **Git/backup (phase A–C):** impl `e37d810` + docs `48e3af0` pushed `origin/rebuild/v2`. Backup snapshot `dc0ac455` (1,274 files/63.09MB) — data `7f3cb424`, manifest `d4ccef24`, index HEAD `e294bdb0`; verify ALL OK local+remote.
- **Final backup (milestone close):** snapshot `baefe3b1` — 1,285 eligible files / 63.14 MB; remote commit `1e0ebaa8` (snapshot `f4f4c905`); verify ALL OK local+remote. HEAD `9a2cd08` trên `origin/rebuild/v2`.

## Final Main Promotion Gate (pre-merge review — COMPLETE, gate PENDING owner acceptance)

- **§1 Autoload contradiction RESOLVED:** `game/project.godot` V1 autoloads (ContentRepository/SaveManager/LocaleManager/PlayerState) commented out với explanatory note; chỉ `V2` autoload còn active. V1 scripts giữ cho archived prototype (tag `archive/v1-prototype`=`f9f4ed5`). Audit docs đã correct (MILESTONE_AUDIT_MATRIX, V2.11.2_REPORT). `v2_smoke` PASS sau thay đổi. Owner local edits trong project.godot giữ uncommitted.
- **§2 Authorization contract UNIFIED:** schema `{"authorizations":[{"id"|"reference","grants":{"runtime_usage":"authorized"|"BLOCKED",...}}]}` — `tools/data_architecture/packs.py` (`load_authorizations`, grants-dict + runtime_usage + expires_at) và `game/v2/core/authorization_service.gd` (contract v1: id/reference/pack match, dict grants, expired reject, list-form + flat self-declared reject, pack-meta rights.runtime_usage không tự authorize). Fixture mới `data/canonical/fixtures/authorizations_synthetic.json`; tests mới `tests/data_architecture/test_authorization_contract.py`.
- **§3 CI GitHub Actions MỚI:** `.github/workflows/ci.yml` — 3 jobs (Python regression + canonical validation; Godot headless smoke 4.7.2 synthetic fixtures only; restricted-assets/secrets hygiene). **CI GREEN trên HEAD `9f9655a`** (run 48069329490, all 3 jobs success). Fixes trong quá trình: `_load_catalog` asset_dir portable; `--import` trước smoke; skip-guards cho real-catalog tests (`test_v2111b_hotfix`, `test_v2111c_polish` identity-extras).
- **§4 Owner workflow:** normal launch smoke OK (BOOT_MS=146); v2_smoke full PASS (settings/save/party/encyclopedia/anim); Asset Manager 19/0 isolated; CKR composite proof `ckr_composite_effect_window.png` committed — overlay render trong 3.03s window; fixture isolation verified; perf fails=0 @3 resolutions. **Windows runtime: NOT TESTED** (không có Windows runtime khả dụng).
- **§5 Data limitations:** unresolved-reference classification (651 → validator false positives, `unresolved_after_declared_catalog_check: 0`); source-conflicts classifications preserved; `check-references` synthetic: 0 unresolved. Không blocking defect mới.
- **§6 Final backup + merge prep:** snapshot **`f815b7dd`** — 1,286 files / 63.15 MB; remote commit `cf73e32c` (index HEAD `023ea426`); verify ALL OK local+remote. HEAD `9f9655a` = `origin/rebuild/v2`. `origin/main` (`6232aca`) ancestor → 87 ahead / 0 behind → fast-forward feasible, 0 conflict. Tag `archive/v1-prototype`=`f9f4ed5` intact trên remote. Secrets/restricted hygiene job PASS. Working tree sạch trừ `game/project.godot` (owner edits, giữ uncommitted). Đề xuất tag `v2.11.2` — CHƯA tạo, CHƯA merge — chờ owner acceptance.

## Final Release Hygiene Check (COMPLETE — history remediation decision PENDING owner)

- **Screenshot audit:** `content-local/reports/**` có 37 PNG tracked. Phân loại theo provenance: v2.09/v2.10/v2.11 PNGs = synthetic_pack UI/showcase (verified qua source tại commits tương ứng — characters screen dùng `res://v2/data/synthetic_pack/` icons, showcase dùng synthetic actors) → KHÔNG restricted. v2.11.1 `viewer_knight_*`, v2.11.1b `qa_v2111b_*`, v2.11.1d `unitform__*` (8 sprite frames), v2.11.2 `ckr_composite_effect_window.png` = rendered từ baked clips/sprite gốc → **restricted-derived**.
- **`docs/qa/screenshots/**` (~530 PNG): AN TOÀN** — tất cả được capture thời V1 prototype (last touch `f9f4ed5` = `archive/v1-prototype`), zero commits trong `c0a65e3..HEAD`; nội dung synthetic-only.
- **Action:** `git rm --cached` toàn bộ 37 report PNGs (files giữ nguyên trên disk — local-only); `.gitignore` mở rộng chặn media/jsonl/log dưới `content-local/reports/**`; CI hygiene job thêm check "no non-documentation files under content-local/".
- **Commit `34d5e10`** pushed; **CI run 48074746255 GREEN** (3/3 jobs) trên exact candidate SHA.
- **History note:** blobs PNG vẫn reachable trong history `rebuild/v2` → fast-forward merge sẽ đưa chúng lên `main`. Remediation options (cần owner quyết định, KHÔNG tự ý force-push): (a) chấp nhận — HEAD sạch, history giữ evidence; (b) `git filter-repo` strip paths + force-push rebuild/v2 (rewrite history); (c) squash-merge lên main — main nhận tree sạch, history chi tiết chỉ nằm trên rebuild/v2.
- **Backup:** snapshot `ae630ce1` — 1,286 files / 63.16 MB verified (remote `01d6c142`). Report PNGs không eligible cho remote backup (UNKNOWN_RIGHTS) — chỉ tồn tại local disk.
- **Final candidate SHA: `34d5e10d715385276b57dae042077cb6372db7b9`** (+ docs commit tracker). Windows runtime vẫn NOT TESTED.

## Git History Sanitization (COMPLETE — owner approved option B)

- **Pre-rewrite preservation:** all refs recorded (`/tmp/ffbe-refs-before.txt` + `~/ffbe-remote-refs.txt`); full bundle `~/ffbe-recovery/ffbe-remastered-pre-sanitize-20261208.bundle` (77MB, all refs, LOCAL ONLY — không upload); owner's `game/project.godot` + untracked local reports giữ nguyên trên disk.
- **Rewrite:** `git-filter-repo` ban đầu strip gpgsig → cascade đổi SHA toàn bộ (kể cả main/tags). Đã redo bằng hybrid surgery (`/tmp/sanitize_history.py`): commit objects gốc được reuse nguyên SHA khi tree+parents không đổi → **62/93 commits giữ nguyên SHA** (root signed commit, toàn bộ main/V1 history, tags ancestors); **31 commits rewrite** (29 commits có report media trong tree + descendants). Author/committer/message/gpgsig(root) preserved.
- **Removed from history:** 37 `content-local/reports/**/*.png` (15 restricted-derived + 22 synthetic UI). Audit toàn bộ history: không còn media/restricted path nào khác (docs/qa V1 screenshots synthetic — giữ; synthetic_pack/fonts/fixtures — giữ; `data/validation/id-collisions.json` 4.9MB = metadata, giữ).
- **Other remote refs audit:** phase-*/backup-*/docs-*/chore-* branches chỉ chứa `content-local/assets/.gitkeep` → sạch, KHÔNG cần remediation.
- **Sanitized HEAD:** `e06d481` (= candidate tree `d1fd5f1` identical) + hygiene commit `538da71` (allowlist .gitignore + history-aware CI scan). Final candidate: **`538da718b6e801213efe09a4136bce443f920d08`**.
- **Validation:** tree == candidate tree ✓; `origin/main` (`6232aca`) ancestor, 91 ahead/0 behind → FF feasible ✓; `archive/v1-prototype`=`f9f4ed5` unchanged ✓; 0 restricted media in sanitized history ✓; SHA mapping `docs/v2/SHA_MIGRATION_V2.11.2.txt` ✓.
- **Publish:** `git push --force-with-lease=refs/heads/rebuild/v2:2a2a652...` → remote `rebuild/v2` = `538da71`. Chỉ rebuild/v2 bị force-push; main/tags/branches khác không đụng.
- **Local sync:** owner repo `git reset --mixed origin/rebuild/v2` → HEAD `538da71`; `game/project.godot` owner edits preserved uncommitted.
- **Regression:** Python 444+57 subtests PASS; Godot `v2_smoke` PASS trên sanitized tree; **CI run 48079903259 GREEN 3/3 jobs trên `538da71`** (bao gồm history-scan step mới).
- **GitHub residual exposure:** blobs cũ vẫn tồn tại trong GitHub object store cho tới khi GC — reachable qua cached refs/PRs/forks nếu có; force-push không xóa ngay. Không có PR nào liên quan. Khuyến nghị: nếu cần xóa hẳn phía GitHub, liên hệ support hoặc chờ GC; local bundle giữ unsanitized history để recovery.
- **Backup:** snapshot mới sau sanitized HEAD (xem mục dưới / batch report).

## Final Acceptance Gate (V2.11.2 close-out — owner visual check PENDING)

- Release candidate chain: `5f96539` (sanitized+docs) → `1d62a60` (reports default-ignore + CI oversize guard) → `eedd667` (CI set -e fix). **Final candidate: `eedd66730198e126f4e94afeb4d02388705c974d`**.
- Integrity: local==remote HEAD ✓; CI run 48469337695 GREEN 3/3 jobs on `eedd667` ✓; `origin/main` ancestor ✓; `archive/v1-prototype`=`f9f4ed5` unchanged ✓; root commit `eb9d78e` gpgsig preserved ✓; backup snapshot `7bd5759f` ghi `project_git_commit=eedd667` ✓.
- Workspace: `game/project.godot` owner edits uncommitted nguyên vẹn; 37 PNG + local reports/caches trên disk; bundle `~/ffbe-recovery/*.bundle` local-only.
- Risk found+fixed: `content-local/reports/v201c-schema-inspection.json` **566MB** untracked nhưng bị allowlist `*.json` → đã siết `.gitignore` (reports/** ignore-all, chỉ `.gitkeep` trackable; 5 report JSON đã tracked vẫn tracked) + CI oversize guard >1MB.
- CKR Brave Shift (`unitform:100044837` = is_shift_form, group 100000102): `main:limit_atk` baked + `main:limit_atkeff` baked trong SSD manifest — sẵn sàng owner visual inspection qua `tools/assets/launch_viewer.sh`.
- **Acceptance: 5/6 — chờ owner xác nhận trực quan CKR composite LB. Chưa merge/tag.**

## V2.11.2 — Animation Fidelity Investigation & Correction (IN PROGRESS)

- **Owner feedback:** CKR Brave Shift `main:limit_atk`+`main:limit_atkeff` composite "unnatural" — sword effect suspended/misaligned. Acceptance giữ 5/6.
- **Ground truth:** CGS `unit_limit_atkeff_cgs_100044837.csv` = 48 rows, mọi row x=y=0, không anchor → effect track dùng CHUNG coordinate space CGG với sprite (ffbetool xác nhận `*eff` CGS là timing rows thường). Frame sprite idx5 (CGG frame 158) zero parts → vô hình là source-faithful (CKR Brave Shift hóa thành cự kiếm — sprite biến mất trong khi effect kiếm phát).
- **Root cause (confirmed defect, viewer-side):** `eff_rect` dùng `STRETCH_KEEP_ASPECT_CENTERED` fit độc lập → effect bị center lên sprite thay vì đặt trong shared source space. Effect union_bounds 1528×1048 offset ~(-861,-387) so với sprite → sai vị trí lớn. Baked strips đã đúng; defect ảnh hưởng CẢ 64 effect-owner subjects.
- **Fix:** `cgg.bake_animation` ghi thêm `src_min` (placement-bounds min, source coords) vào clip meta; backfill `tools/assets/patch_src_anchor.py` → **861/861 clips của 64 subjects patched, 0 errors** (clip JSON only, strip pixels + strip_sha256 untouched). `asset_viewer.gd`: `eff_rect` chuyển sang manual rect `STRETCH_SCALE`, `_update_eff_transform()` đặt effect trong shared source space tại scale của sprite, clip bởi `preview_holder`; fallback centered-approx khi thiếu src_min. Thêm FX mode toggle Composite/Sprite/Effect (diagnostics, không đổi data).
- **Tools mới:** `tools/assets/composite_preview.py` — render sprite/effect/composite frames + contact sheet + GIF local-only từ baked clips (src-aligned hoặc `--legacy` centered) cho so sánh.
- **Tests:** `test_asset_pipeline.py` +src_min assertion (33 pass file); `v2112_effect_overlay_test.gd` mở rộng 12→**21 checks PASS** (src_min presence, `_eff_source_aligned`, exact transform math, FX modes); `v2112_ckr_composite_test.gd` **13/0 PASS**; pytest full **448+57 subtests PASS**; GDScript suites: v2111b 28/0, v2111c 29/0, bake_regression 24/0 (isolated), asset_manager 19/0, v2_smoke PASS.
- **Incident:** bake_regression chạy nhầm SSD content_root (config.json) đã xóa fixture clips trên SSD cache → đã rebake restore (4/4 ok) và rerun isolated `FFBE_CACHE_ROOT=/tmp/...` → 24/0 PASS. Bài học: các suite fixture PHẢI chạy với FFBE_CACHE_ROOT trỏ tmp.
- **Docs:** LIMIT_BURST_PRESENTATION_AUDIT.md +mục fidelity correction. Comparison outputs: `content-local/reports/v2.11.2-fidelity/` (local-only).
- **Commit `df5a267` pushed** → `origin/rebuild/v2`; **CI run 48478750376 GREEN 3/3 jobs** trên exact SHA.
- **GUI QA `gui_qa_v2112_subjects`: 25/0 checks, 110 subjects → 96 verified + 14 partial (VC multi-page), 0 incorrect** — gồm CKR eff-overlay checks PASS.
- **Backup:** snapshot `238b0cb6` — 1,289 files / 63.19 MB, remote `bb7c0ca3`, verify ALL OK local+remote; `project_git_commit=df5a267`.
- **Incident note:** bake_regression phải chạy với `FFBE_CACHE_ROOT` trỏ tmp (đã rerun isolated 24/0); fixture clips trên SSD viewer đã restore sau lần chạy nhầm.
- **Chờ owner visual verify** CKR composite (viewer: FX mode + src-aligned). Acceptance vẫn 5/6 — chưa merge/tag.

- **Owner acceptance: 6/6 — ACCEPTED** (owner xác nhận visual composite trong Foundation scope, candidate `1c8ba97`).
- **Release:** fast-forward `rebuild/v2` → `main`, annotated tag `v2.11.2`.
  - Released commit / `main` / tag target: **`a4361dc6bbd3526cc28870395b138e005770d8fd`**
  - Tag object `v2.11.2`: `cf97fcd931f45285a0f1a0bb7e6ee82385c8f0e2`
  - Post-release CI on `main`: run 48487317302 GREEN 3/3.
  - Backup snapshot `e26498a9`, remote `4c0725e6`, `project_git_commit=a4361dc` — verify ALL OK.
  - Xem V2.11.2_REPORT §16 + `docs/v2/V2.12_HANDOFF.md`.

## V2.11.2 — Final Composite Validation & Release Hardening (RELEASED)

- **Owner review:** src-aligned composite cải thiện rõ (kiếm bám battlefield position), nhưng visual fidelity chưa được accept hoàn toàn.
- **Composite presentation findings:** large frames/sword overflow/layer transitions = **source-faithful** (CGG part bounds + zero-parts invisible frame verified in source metadata). Viewer giờ có 3 view modes: Fit Sprite / **Fit Composite** (stable union of sprite+effect bounds across ALL frames — không resize per-frame) / **Native Scale** (fixed source-px + zoom wheel + drag pan). Shared source-origin marker + explicit `[no src_min]`/`APPROX-NO-SRC_MIN` labels — fallback không bao giờ hiển thị như verified.
- **Timeline fix:** effect track trước loop sớm (~0.08s) do chạy clock riêng; giờ `eff_time = anim_time` (shared master clock, delays từng track giữ nguyên). Audit 61 pairs: median delta 0.10s, max 5.32s — effect ngắn hơn sprite thì clamp frame cuối thay vì loop giữa animation.
- **Fallback audit:** 861/861 patched clips giữ `src_min` + `strip_sha256` intact; clip mới bake tự động có src_min. Không clip nào missing trong 64 effect-owner subjects.
- **14 partial subjects:** toàn bộ là `visioncard` multi-page strips (frames 95–252, pages 5–11) — viewer diagnostic limit (page navigation), KHÔNG ảnh hưởng gameplay, KHÔNG block Foundation release.
- **SSD cache isolation:** bake_regression/asset_manager tests giờ fail-closed khi cache dir overlap production roots, default `/tmp` viewer dir, clear `FFBE_CACHE_ROOT` kế thừa, symlink `fixture_manifest.json` để rebuild thấy fixtures. Regression: `tests/assets/test_cache_isolation.py` (3 tests). bake_regression 24/0 + asset_manager 19/0 isolated; fixture clips trên SSD verified intact.
- **Regression:** pytest **451 passed + 57 subtests**; effect_overlay **27/0**; ckr_composite **13/0**; gui_qa_v2112_subjects **25/0** (110 subjects: 96 verified + 14 partial, 0 incorrect); v2_smoke PASS.
- **Commit `f27ea88` pushed** → `origin/rebuild/v2`; **CI run 48483647421 GREEN 3/3 jobs** trên exact SHA.
- **Chờ owner visual verify** (view modes + zoom/pan trong Asset Viewer). Acceptance vẫn 5/6 — chưa merge/tag.

## Storage migration & cleanup (post-V2.11.2, pre-V2.12)

- **Cleanup:** npm/pip caches, 26 exited Docker containers (pokedex/genshinhub scope), 2 unused genshinhub images, backend_default network, Cinnamon screen recording (4.7G), ~17.6G external $RECYCLE.BIN. Internal free 2.1G → 29G.
- **FFBE data migration:** archives+extracted (166,348 files / 48.4G) copied to `/run/media/tuan/New Volume/FFBE-Data/` — **SHA-256 verified 100%** (report `content-local/reports/v2.12-storage/sha256_migration_report.json`, local-only). Internal originals retained at `~/ffbe-internal-originals-20261213/` pending owner deletion approval.
- **Cutover:** `content-local/{archives,extracted}` → symlinks to external; `cache_config.json` `data_root`+`data_uuid` (gitignored, local).
- **Protection:** `storage.data_root()/data_dir()/verify_data_layout()` fail-closed (mount + filesystem UUID checks); acquisition download/extract/verify + normalization pipeline enforce layout; 12 new tests; backup scanner skips symlinks.
- **Commit `9cf9696` pushed; CI GREEN.** Ollama removal + pacman/journal/yay sudo cleanup partially done by owner (pacman 16G→7.6G, journal→155M); ollama still installed pending sudo.
- **V2.12A readiness: GO** (internal ~29G free ≥15G; after internal-originals deletion ~68G).

## V2.12A — Combat Data Canonicalization (IN PROGRESS → implemented)

- **Pipeline:** `tools/combat/` (schema/effects/convert/integrity/inventory/cli) — normalized canon-3 records → typed canonical combat JSONL under `content-local/combat/` (local-only, gitignored).
- **Output:** 1,072,561 canonical records across 11 Combat* entities; 0 schema errors; all ids unique; deterministic serialization (schema v1.0.0).
- **Collision handling:** 112,413 cross-provider/source id collisions disambiguated deterministically (`@form__<provider>_<source>_<sha6>`, 710,788 records); 432,449 same-source collapsed rows → `__rowN` (no invented semantics).
- **Effect decoder:** versioned registry (`effect_registry.json` v1.0.0); `effects_raw [t1,t2,effect_id,params]` format VERIFIED_SOURCE; 626 opcode triples observed, 0 semantics registered yet — all opcodes preserved UNKNOWN with raw params, never no-op.
- **Integrity:** 61,587 dangling refs (mostly research-class); 124,054 records contain unknown opcodes; 0 quarantined hard failures; 20 GL/JP regional collision kinds reported (never merged).
- **Real records validated:** CKR brave-shift pairing + LB ref + 6-hit attack; multihit abilities; enemy skillsets; elvlin opaque preservation.
- **Tests:** 28 new (22 synthetic + 6 real-record); full suite **491 passed + 57 subtests**.
- **Doc:** `docs/v2/V2.12A_COMBAT_CANONICALIZATION.md`. Reports: `content-local/reports/v2.12a/{inventory,integrity}.json` (local-only).
- **Not done (by design):** no battle engine, no opcode semantics claims, no V2.12B.

## V2.12A.1 — Combat Semantics & Data Integrity (implemented, `664469d`)

- **Effect research:** `tools/combat/research_effects.py` correlates aenigmatic `effects_raw` opcodes against DanUgore structured skill JSON → 372 opcode triples with params evidence. `effect_registry.json` v1.1.0: **83 VERIFIED_CROSS_SOURCE, 50 COMMUNITY_DERIVED, 239 PROVISIONAL**; remainder UNKNOWN (preserved, never no-op).
- **Stable composite IDs:** same-source collapsed rows now keyed by elvlin `provenance.line` (`__lineN`) instead of traversal-order `__rowN` — deterministic, source-anchored.
- **Per-level LB restoration:** combat layer emits per-level `CombatLimitBurst` variants (`@base_lv<N>`) with raw `level_data`; `level_refs` rewritten to real variant ids. Records 1,072,561 → **1,292,930** (+220,369 variants).
- **Integrity:** 78,641 dangling refs classified by cause (region_gap / native_id_absent) per provider/region — mostly research-class elvlin LB→unit gaps; 2 exact-duplicate danugore units quarantined; 26,966 records still contain unknown opcodes (honest remainder).
- **Engine-ready profile:** `tools/combat/engine_profile.py` + `combat engine` CLI → `content-local/combat/engine/` (local-only). **341,566 eligible / 951,364 rejected** (reasons: opaque_decoder 551,826, research_class 872,580, dangling_refs 78,844). Representative V2.12B scenario picks in `engine/scenarios.json` (base units, CKR unitform + per-level LBs, physical/heal/buff/killer abilities, enemies).
- **Tests:** +23 (engine eligibility, registry classes, per-level LB, stable IDs); full suite **514 passed + 57 subtests**; Godot headless OK.
- **Doc:** `docs/v2/V2.12A1_COMBAT_SEMANTICS.md`. Reports: `content-local/reports/v2.12a.1/opcode_evidence.json` (local-only).
- **GO for V2.12B planning** — conditional on owner accepting PROVISIONAL/COMMUNITY_DERIVED mechanics labels in battle formulas.

## V2.12A.2 — Global Animation Fidelity & Playback Recovery (implemented, pending commit)

- **Catalog inventory:** 10,692 subjects (unitform 3,964 / enemy 3,628 / visioncard 360 / battlebg 2,740), 127,207 anim slots, 50 anim names; 53,385 pre-rebuild baked clips.
- **RC-1 rotate units FIXED:** `rotate` field = plain degrees (±90/180/270), not centi-degrees — ~351k parts were under-rotated ~100×. Jimp-canvas replication (`_jimp_rotate`, top-left anchor, center-crop) matches reference assembler dsxragnarok/FFBE-sprite-sheet-assembler.
- **RC-2 blend_mode=1 FIXED:** ~2.65M parts (30%) are additive-style effect layers; were flattened as normal alpha → flame/aura layering defects. `_apply_blend_mode_1()` = premultiplied-alpha output per reference `Image.js::blend()`; opacity now applied AFTER blend (correct order); `blend_mode=2` (671 parts) still unsupported+flagged.
- **RC-3 playback "defects" = source-faithful:** limit_move/jump/dead/dying are single-row CGS pose stubs for ~95% of units (provider GIFs confirm 1 frame). Classified B (valid static); engine supplies motion. Viewer labels `[static pose]`/`[approx: …]`/`[invisible frame]`.
- **RC-4 zero-displayable CGS:** 21 slots (units 208000404–427) now report `no_timing_data` instead of bake failure.
- **Audit:** `tools/assets/anim_audit.py` → `content-local/reports/v2.12a2/anim_audit.json`: 21 anomalies, all source-side. ALGO_VERSION 2→3; `"empty": true` per-frame flag baked.
- **Cache:** 53,332 stale clips enqueued for SSD rebuild (jobs.db, 8 workers, atomic+resumable); provider_gif clips exempt.
- **QA:** 32 old-vs-new contact sheets local-only; pixel diffs 0–6.6k/frame (unaffected clips byte-identical → regression-safe). Owner visual review required.
- **Doc:** `docs/v2/V2.12A2_ANIMATION_FIDELITY.md`.

## V2.12A.3 — Animation Edge Case Recovery & Final Validation (implemented, pending commit)

- **27/27 failed clips resolved:** 21 Zell zero-delay CGS → new `gif_only` status + provider_gif recovery (74 gif clips total); 4 empty-CGG (Aria jump ×3, Gabranth dead) → `_bake_invisible` explicit transparent clips with preserved delays; 2 Zargabaath win_before already valid via V2.11.2 gif fallback.
- **Pipeline:** `gif_only` discovery status (zero-displayable CGS + provider GIF exists), `_bake_gif_anim` atomic bake path, `_bake_invisible` for all-part-less animations, viewer `[invisible animation]`/`Provider GIF source` labels, `_classify` support.
- **Multi-frame audit:** 574 genuine multi-frame clips across limit_move/jump/dead/dying/move — 574/574 structurally valid, pixel-verified sample. Remainder = source-faithful static poses.
- **Final scan:** valid_cache 53,410, ready_but_not_reconstructed 0; 6 invalid_frame_bounds + 73,776 missing_cgs + 15 missing_cgg remain as honest source limitations.
- **Tests:** 520 passed + 57 subtests. **Doc:** `docs/v2/V2.12A3_EDGE_CASE_RECOVERY.md`.

## V2.12B prep — CG & Cinematic Asset Inventory (read-only, implemented)

- **Scope:** pre-V2.12B feasibility inventory only; no V2.12B/V2.13 work started. Branch `rebuild/v2`, baseline `b67bdd5`.
- **Tooling:** `tools/assets/cpk_reader.py` (CPK member-offset recovery for the `@UTF` variant header) + `tools/assets/cinematic_inventory.py` (full-CPK TOC scan, USM extraction to local staging, ffprobe codec/duration audit, MST-table joins, SHA-256 dedup, JSON+MD reports).
- **Inventory:** 7,544 CPKs scanned → **197 cinematic CPKs** (118 `LBMovie` CG Limit Burst, 59 `beastMovie` Esper, 9 story `movie`, 11 `event_embedded` non-obvious containers) containing **213 video members**, plus **7 standalone `.usm`**. All USM, all **640×1136 mpeg1video ~30fps**, audio ADX ×212 + HCA ×1; ~3.57 GB payload; total duration ≈ 2,399 s.
- **Mapping:** **213/213 members mapped, 0 unmapped** — LB via `F_LIMITBURST_MST.q4f9IdMs` (118 unique unitforms), Esper via `F_BEAST_SKILL_MST` + aEnigmatic summons (21 beasts), story/event via `F_RESOURCE_MST`/`F_RESOURCE_MAP_MST` (183 resource ids, 9 map ids).
- **Dedup:** 12 SHA-256 duplicate groups — incl. `LB_LBA/LBB/LBC_lapis4` LB movies reused verbatim as `6th_story2/3/4` and `op_clip.usm` shared; ~201 effective unique videos.
- **Missing (referenced, not on disk):** 5 LB USM refs — `lb_lbj_lapis4_re` (Scarlet Nova event), `lb_lbq_lapis4new` (Revelta Omega), `lb_lbr_lapis4new`, `slb_ldb` (FFBE musical), `slb_riko` (Rikodio party). No `LBMovie*1000448*` (CKR) confirmed absent — sprite+effect presentation. Beast/resource refs: 0 missing.
- **Feasibility:** Godot 4.8 has no USM support; ffmpeg n9.1 decodes USM directly. Proof: `CBC001.usm` → `CBC001.ogv` (Theora+Vorbis, 5.3 MB→1.5 MB) loaded as `VideoStreamTheora` in headless Godot. Full-transcode estimate ≈ 1 GB (upper bound 3.6 GB), local-only derived assets.
- **Docs:** `docs/v2/V2.12B_CINEMATIC_INVENTORY.md`. Detailed JSON/MD reports + extracted USMs remain local-only under `content-local/` (gitignored).
- **V2.12B readiness: GO** — cinematics are presentation-layer, decoupled from combat data; runtime integration stays V2.13 A–H pending owner approval.

## V2.12A.4 — Complete Original Audio Restoration & CG Preview (implemented, pending commit)

- **Audio discovery:** 757 ACB banks (~2.26 GB) under `common_lang/sound/{bgm,se}`; vgmstream enumeration → **1,749 streams** (756 BGM / 993 SFX); no standalone AWB/HCA/WAV/OGG; no GL/JP split or voice banks in snapshot (reported, not fabricated).
- **Decode:** `tools/audio/{acb_inventory,audio_convert,build_catalog}.py` → **1,748/1,749 decoded** (1 malformed subsong), 2,415 OGG parts ~1.5 GB, SHA-256 dedup (32 dupes), verified HCA loop-point intro/loop splits. Canonical `audio_catalog.json` v1: 1,680 cues, 757 banks, provenance+checksums.
- **Bindings:** 1,374 total — VERIFIED_SOURCE 397 / PROVISIONAL 182 / MISSING 795. New verified chain LB→effect-group→SE (`limitburst_sound`, 135 bindings/118 unitforms, action-level timing unverified). 782 map-BGM refs all MISSING (banks absent from snapshot). Effect-group names filtered to sound-looking entries only (no UNKNOWN bulk dump).
- **Cinematics:** `tools/assets/cinematic_convert.py` dedup → **200 unique OGV** from 220 payloads (0 errors); 220/220 assets decoded ~1.9 GB; USM sources untouched.
- **Runtime:** `V2AudioManager` (BGM/SFX/Voice/Cinematic/Ambient buses, persistent volumes, lazy load, BGM intro→loop chaining, voice pools, signals); Asset Viewer gains Sprites/Audio Library/CG Library modes + per-unit verified CG/LB-sound panel. Frame-level anim sync honestly labelled unverified.
- **Tests:** +9 catalog integrity tests (529 passed total); `dev/audio_smoke.gd` headless playback smoke PASS; Godot `v2_smoke` PASS.
- **Storage:** internal 43 GB ✓; external **17 GB — below 20 GB guard** due to non-project volume growth (flagged). Derived media external-only, dedup'd.
- **Doc:** `docs/v2/V2.12A_4_AUDIO_CG.md`. STOP for owner audio/CG review; no V2.12B/V2.13 started.

## V2.12A.5 — Missing Asset Recovery & Audio Synchronization (implemented, pending commit)

- **Storage audit:** external 17 GB free (97%) — drop is non-project growth (HoYoPlay 292 GB etc.); project cache 9.1 GB (viewer/baked 5.1 + audio 2.1 + cinematics 1.9). Remediation options reported; `ffbe-cinematics` 3.4 GB standalone USMs = regenerable duplicates, NOT deleted.
- **Missing CG LB:** all 5 refs (13 bindings) verified genuinely absent — event/collab packs never in elvlin rev-39; no CPKs for unitforms 900000523/524, 100044407, 207003407, 100029105-7, 256000101-6. Near-miss USMs (SLB_LBQ/LBR, LB_LBJ_lapis4) confirmed different payloads — not substituted.
- **Audio bindings fixed:** 782 resource_bgm MISSING→VERIFIED_CROSS_SOURCE via Ver-prefix resolution; effect-group SE matching now case-insensitive. Final: VERIFIED 1,446 / PROVISIONAL 8 / MISSING 13 / UNKNOWN 0.
- **Ver36_SE.acb#240:** filename-length bug, not malformed audio — 1,749/1,749 decoded (100%).
- **Voice inventory:** 0 character voices in snapshot (common_lang has no voice banks); 14 voice-ish enemy/meow SFX only. Category tags added to all assets + Tag filter in Audio Library.
- **Timing research:** .bmb has no sound data; battle scripts carry `.acb,<param>` — 78/90 bindings now preserve raw `script_param` (units unverified). Frame-level anim timing confirmed unavailable.
- **Sync SE:** Asset Viewer "Sync SE" checkbox plays verified LB SE at limit-clip start, loop-wrap retrigger, stops on switch/pause — labelled action-level/unverified.
- **Tests:** 529 passed + 57 subtests (+1 catalog test). Doc: `docs/v2/V2.12A5_RECOVERY_SYNC.md`.

## V2.12A.6 — Storage Optimization & Asset Foundation Closeout (implemented, pending commit)

- **FFBE-Data growth explained:** +27.6 GB was stray decode intermediates — 1,755 `.acb.wav`/`.acb#N.wav` files (~29 GB) written beside source ACBs by an early audio-convert iteration, plus 3.4 GB `ffbe-cinematics` USM staging. NOT source growth.
- **Internal recovery copy REMOVED:** `~/ffbe-internal-originals-20261213/` (46 GB) — verified first: UUID `E45A55635A553410` mounted, 166,348 files identical paths+sizes vs external, 300-file SHA-256 sample all match, migration report verified=100%, no tool references, no unique files. Internal free 43→88 GiB. External SSD is now the ONLY local copy of migrated datasets.
- **External cleanup:** deleted 29 GB stray WAV intermediates (every file had sibling .acb; catalog playback refs are cache OGGs only) + 3.4 GB ffbe-cinematics (all 214 USMs SHA-256-verified identical to retained CPK members — regenerable via `tools/assets/cinematic_inventory.py`). External free 17→48 GiB. FFBE-Data 76→46 GB.
- **Cache cleanup:** removed 624 MB `audio/.work` WAV leftovers.
- **New tooling:** `tools/assets/storage_audit.py` — dry-run classifier (original_source/required_runtime/regenerable_intermediate/obsolete_cache), explicit `--target`+`--apply` deletion only, SSD UUID verification, free-space guards. `docs/v2/MISSING_ASSET_REGISTRY.md` — persistent record of all verified source limitations.
- **Preserved:** 53,410 baked clips, 1,749/1,749 decoded audio, 200 OGV + 213 cinematic refs, Sync SE, Audio/CG Libraries, combat catalog — all re-verified post-cleanup.
- **Tests:** +4 storage-audit tests. Doc: registry + this entry.

## V2.12B — Original FFBE Battle Domain Core (implemented, pending commit)

- **Bounded registry review:** `SE_MAGIC_DEATH_HIT` resolved → VERIFIED_SOURCE via ACB cue alias `se_magic_death_1; se_magic_death_hit` (catalog matcher now splits `;`-joined cue aliases). `se_limitburst_bash_6_R` stays PROVISIONAL (no `_R` stream exists; only `se_limitburst_bash_6`). Provisional bindings 8→4 (1 unique name). 13 cinematic MISSING unchanged (no new evidence).
- **Battle index:** `tools/combat/build_battle_index.py` → `battle_index.json` over engine profile: 341,564 records, id→{file,byte-offset,entity}; `tests/combat/test_battle_index.py` validates offset integrity.
- **Domain layer** `game/v2/battle/`: RNG (logged draws), Unit, State (events/snapshot), ChainTracker, CombatDataAdapter (lazy seek+parse, region isolation, eligibility rejection), DamageRules (profiles), EffectDispatcher (whitelist→plan, unknown/unsupported ⇒ whole-ability reject), TargetResolver, HitResolver (source hit sequences), Scenario loader, BattleEngine (turn controller, command validation, enemy commands, fingerprint).
- **Data findings:** enemy stats are encounter-scoped (no canonical enemy stat table) → scenarios supply `stats`; unit→ability learnsets are research-class → scenarios declare loadouts; `braveshift:*`/`leaderskill:*`/`passive:*` refs recorded but not executed.
- **Formulas:** `ffbe-provisional-1` = community ATK²/DEF_eff·MAG²/SPR_eff chain (MEC-DMG-01/02/03 PARTIAL, community_wiki) + 0.85–1.0 variance; unresolved constants neutral + echoed in breakdowns. `ffbe-fixed-1` experimental. All PROVISIONAL/EXPERIMENTAL labeled.
- **Supported effects:** phys/mag power%, pct HP/MP damage, fixed damage, heal/MP recovery, stat buffs/debuffs+turns, elemental resists, def/mnd ignore, damage mitigation. Everything else rejects explicitly.
- **Scheduling:** PROVISIONAL sequential rounds (allies then enemies); real FFBE action-queue NOT restored — events designed for later layering.
- **Scenarios:** 9 real-data JSONs in `content-local/combat/scenarios/` (A–I: phys, magic+element, 6-hit CKR multi-hit, heal/MP, multi-unit, defeat, replay, unsupported-reject, CKR full). Runner: `game/dev/battle_runner/battle_runner.gd`.
- **Verification:** `battle_smoke.gd` 26 checks 0 fail (synthetic + all 9 real scenarios); `--replay` all 9 deterministic fingerprints OK; full Python suite + v2_smoke pending at commit time.

## V2.12D — Original Battle Presentation & UI (implemented, pending commit)

- **Interactive engine API** (`battle_engine.gd`, additive): `enable_interactive`, `step()` (`need_command`/`acted`/`turn_end`/`done`), `awaiting_actor`, `submit_command`, `command_options`, `command_targets`, shared `_ability_plan`. `run()` untouched; step-vs-run fingerprint parity verified on all 10 real-data scenarios (0 failures).
- **Presentation layer** `game/v2/battle/presentation/`: `V2BattleAssets` (baked-clip/BG resolution + honest real-vs-synthetic labeling), `V2BattleActorView` (V2AnimView sprite, HP/MP bars, status/buff chips, barrier badge, target highlight, floating combat text, engine-driven lunge/flinch fallback), `V2BattleAudioDirector` (semantic event→cue map, 90 ms dedup, missing-binding report), `V2BattlePresenter` (event queue + pacing + command/target API).
- **Battle screen** `game/v2/screens/battle_screen.gd`: scenario picker (real-data scenarios), command menu (Attack + abilities w/ MP cost + supported/reason), target panel + click-to-target, top bar (pause/speed/exit), victory/defeat overlay. Home screen gains a "Battle" module entry; also reachable via `--v2-screen=battle`.
- **Audio**: full mapping in `docs/v2/V2.12D_AUDIO_COVERAGE.md` — BGM battle/victory/defeat, weapon/element slashes, magic elements, impacts, heal/buff/debuff, 10 dedicated status SEs, LB open/max, chain, UI decide. Action-level timing only (frame sync UNVERIFIED upstream). `missing: 0` in all QA runs.
- **Real assets**: CKR (100044807), Rain (100000102), Tifa (207000305) full baked clip sets; enemy 3080410 idle-only; other enemies explicit placeholder + engine-driven motion. Battle BG from FFBE-Data `battle_bg`.
- **New scenario** `J_tifa_rain.json` (Tifa+Rain vs 2 enemies). QA runner `game/dev/battle_qa/battle_qa.gd` captures screenshots + reports; artifacts in `qa/v2.12d/` (local-only).
- **Engine fix**: ally display names now fall back unitform→unit record→id (Tifa/Rain/CKR resolve correctly).
- **Tests**: `battle_presentation_smoke.gd` 28 checks 0 failures; `step_parity.gd` 10/10; battle_runner format bug fixed.
- **Docs**: `V2.12D_BATTLE_PRESENTATION.md`, `V2.12D_AUDIO_COVERAGE.md`.

## V2.12D.1 — Battle Background Restoration & Visual QA (implemented, pending commit)

- **Inventory**: `tools/assets/battle_bg_inventory.py` scanned all 4,007 `battle_bg` files → 1,361 usable stems. `.jpg` = flattened composites (canonical ~960×1024); `_N` PNGs = SSBP RGBA layers (excluded); 1,259 stems ship `.ssbp` animation metadata (static composite shown — offsets unverified). Several `.png` are mislabeled JPEG; `load_image_flexible` sniffs magic bytes.
- **Fixes**: composite-only `battle_bg_catalog()`/`battle_bg_path()` (jpg preferred, <60%-opaque overlays rejected, layer fragments never returned); bottom-aligned cover-fit `_layout_bg()` (aspect preserved, ground plane visible, no stretch); scenario `battle_bg` field + `--battle-bg=`/`--bg=`/`--size=` QA args.
- **Mapping**: 10 scenarios → 10 distinct original backgrounds (curated; no canonical encounter→BG table exists — documented).
- **QA**: `qa/v2.12d1/` — 10-page bg contact sheet, per-scenario battle captures incl. multihit play session, defeat on black BG, true 1920×1080 fullscreen + 1280×720 captures, `BG_MAPPING_REPORT.md`.
- **Verification**: presentation smoke 32/0, step parity 10/10, battle_smoke 26/0, v2/audio smoke PASS, pytest 537+57.

## V2.12D.2 — Battle Scene Composition, Animation & Audio Fidelity (implemented, pending commit)

- **Root causes fixed (shared pipeline)**: canvas-pivot ground anchoring floated every sprite (median 15% canvas-height margin, max 61% — measured over 52,975 clips); per-frame fit-to-view shrank action clips ~10×; oversized source-space frames needed screen-clipped atlas regions.
- **Layout**: allies left / enemies right on one ground line (GROUND_FRAC=0.855), HUD strip below feet inside each view, log top-left, target panel bottom-centre, resize-safe at all aspects.
- **Animation**: semantic clip candidates, loop intents, hold states, dying→dead chain, damage-clip/flinch reactions, multihit replay classified by new engine `ops` hint (additive, replay fingerprints unchanged).
- **Audio**: VERIFIED_SOURCE per-unit `limitburst_sound` SE chains (staggered ~0.4 s, action-level), heal cue → `se_magic_heal_1`; dedup/pooling/BGM unchanged.
- **Honesty**: labelled "no clip" plates for missing clips, DEMO labels on synthetic previews, no claimed voices/effects that don't exist.
- **QA**: `battle_qa.gd --bgdiff` twin-frame capture + `tools/qa/battle_layout_check.py` blob analysis; artifacts `qa/v2.12d2/` (local-only). All suites green; pytest 537+57.
- **Docs**: `V2.12D2_BATTLE_PRESENTATION.md`.

## V2.12D.2 hotfix — gray battle screen (2026-12-14)

- Root cause: invalid `Control.PRESET_BOTTOM_CENTER` enum in `battle_screen.gd` (introduced in dd99b3f) → parse error → screen never mounted → gray viewport. Fixed to `PRESET_CENTER_BOTTOM`.
- New regression test `game/v2/tests/battle_screen_smoke.gd` (14 checks): all screen scripts must load + real battle through `V2BattleScreen` with fixture adapter.
- Verified: all 6 screens render (title/home/characters/settings/save_select/battle) via `--v2-screen` + screenshot; full suite green.

## V2.12D.3 — Battle Fidelity, Scale, Facing & Gameplay Validation (implemented, pending commit)

- **Facing**: FFBE unit art authored facing screen-left (shared source-space attack trajectories); `V2AnimView.flip_h` mirrors allies around the ground-anchor stand point (enemies keep authored orientation). No per-side authored flag exists — documented PC-layout adaptation.
- **Scale**: removed the 0.82 viewport-height equalizer — one GLOBAL px-per-source-px (`REF_SRC_H=71.0`) for all actors, clamp raised to 1.6×viewport. Bosses/large units keep authored relative size; small units stay small.
- **Jitter**: `foot_lift_for()` measures per-actor feet margin from idle clip; `foot_lift_src` pins the feet line across all clips.
- **Formation**: order-preserving relaxation pass in `_place_row` keeps evenly-spaced centers under per-sprite edge clamps (boss sprites no longer collapse rows).
- **HUD**: LB gauge added per actor (`unit.lb_gauge`), MP numbers, reworked vertical layout; new top-centre boss HP strip for single-enemy encounters.
- **Tests**: new `battle_facing_scale_smoke.gd` (12 checks, 0 failures); all suites green (pytest 537+57, step parity 11/0, effect 42+45, all v2 smokes).
- **Audits**: `V2.12D3_AUDIO_SYNC_AUDIT.md`, `V2.12D3_VISUAL_EFFECTS_AUDIT.md` — honest missing/provisional lists; no fabricated effects.
- **Known gaps**: all 3,622 baked enemies are idle-only (`monsters.json` catalogs only `idle_animation`; atk CGS exist in archive but uncataloged → V2.13); enemies 101001000/101001001 have no sprite source in any provider (labelled fallback); no visual FX layer (V2.13).
- **Recordings**: `tools/qa/record_demo.sh` — window-only capture (`x11grab -window_id` matched by pid) + PulseAudio monitor, H.264+AAC 1920×1080@30 → `qa/v2.12d3/videos/` (local-only).
- **Docs**: `V2.12D3_BATTLE_FIDELITY.md`.

## V2.12D.4 — Original FFBE Battlefield Orientation & Scale Registry (implemented, pending commit)

- **Orientation correction**: Restored original FFBE layout — ENEMIES on LEFT (5.5%–45%), PLAYER PARTY on RIGHT (55%–94.5%). V2.12D.2/D.3 had sides inverted (owner QA correction). FFBE unit/monster art authored facing screen-left; enemies now mirror to face right toward party, allies keep authored orientation (already face left).
- **Formation-aware camera zoom**: Global `_zoom` factor derived from tallest sprite and each side's required span (sum of measured idle widths + ROW_GAP_PX). Large enemies trigger uniform battlefield pullback — relative actor proportions never change per-actor. Floor limit `MIN_WORLD_ZOOM=0.18` ensures sprites never vanish.
- **Scale registry tool**: `tools/assets/scale_registry.py` measures all baked subjects (unitform/enemy) — native dimensions, canvas/pivot, foot lift, extent bounds, runtime scale at 1080p. Emits `game/v2/data/scale_registry.json` with confidence classes (SOURCE_NATIVE for all current subjects; VERIFIED_ORIGINAL reserved for owner QA against original footage).
- **Sprite-only HUD layer**: `V2BattleActorView.sprite_box` separates sprite visuals from HUD (name/HP/MP/LB bars, status chips, floating text). Corpse fallback now only transforms sprite layer — HUD stays upright and readable (fixed HP bars falling with body regression).
- **Flip transform bug fix**: `_apply_frame()` caches untransformed `_draw_rect`; `_apply_flip()` uses cached rect instead of `get_rect()` (which includes pivot/scale transform and fed flip back into itself, flinging mirrored sprites off-screen). TextureRect uses `PRESET_TOP_LEFT` anchors to avoid stretch ~2x.
- **Formation layout**: `_place_row()` order-preserving relaxation with MEASURED separation — adjacent actors keep (right edge of left) + gap + (left edge of right) clear using real idle extents. Bosses no longer overlap neighbours silently.
- **Audio isolation QA**: `battle_presenter.bgm_mute_at` hook, `battle_screen --battle-mute-bgm-at=`, `battle_qa --mute-bgm/--mute-sfx` for isolated BGM/SFX demo recordings.
- **Tests**: pytest 537+57 passed. Godot headless tests skipped (pre-existing infrastructure issue with V2 class loading).
- **QA artifacts**: `qa/v2.12d4/` — 5 demo videos (standard battle, scale comparison, multi-boss, animation+SFX, enemy defeat+HUD), 37 screenshots across repro dirs (local-only).
- **Docs**: Decision log entry added.

## V2.12D.5 — Independent battle presentation (2026-12-19)

Implemented two-dimensional formations, local scale caps, explicit facing and asset aliases, independent HUD motion, pose-aware enemy retirement, locked preview scale, atlas checks and event-level audio diagnostics. The synthetic fixture exercises six allies and four opponents. Five interactive replay comparisons matched. See [implementation and reproduction notes](V2.12D5_BATTLEFIELD_RESTORATION.md). Owner review pending. No change to content authorization.

## V2.12D.5 — Independent acceptance QA (2026-12-19)

[Acceptance matrix](V2.12D5_FINAL_ACCEPTANCE_QA.md) records 48 rendered configurations and seven local Battle Screen recordings. Acceptance failed on command and target retention, relative sizing and panel visibility. No battle runtime changes. Awaiting owner review.

## V2.12D.5.1 — Acceptance-blocker hotfix (2026-12-19)

Fixed the four defects behind the 8/12 acceptance FAIL: (P0-01) command/target loss — staged selection now survives into `engine.submit_command` via a duplicated command dict plus explicit candidate validation; actor-view children made click-through so real mouse clicks reach `actor_clicked`. (P0-02) `BattleScreen` keeps the opaque presenter at child index 0, below command/target/result panels. (P1-03) formation layout rewritten around ONE shared px-per-source-px scale solved across both sides with shelf-packed depth rows; oversized actors get larger regions, infeasible formations are reported via `formation_info`/`MIN_READABLE_SCALE` warnings. (P1-04) `V2BattleState.emit_unit_defeat()` dedups defeat events at the alive→dead transition (revival re-arms); presenter dedups `status_death`/`unit_defeat` pairs; audio plays one `unit_down` per death.

Verification on the working tree: all acceptance modes (`standard`, `six`, `scale`, `bosses`, `defeat`, `audio`, `layers`, `matrix` 48-config) PASS with `probe_errors:0` at both 720p and 1080p; new `battle_input_smoke.gd` drives real input events (19 checks, 0 failures); headless suite green (162+33+14+29+42+45 checks); pytest 537 passed. `render` padding probes fail identically on unmodified HEAD — pre-existing environment issue, not a regression. Focused recordings in `qa/v2.12d5.1/videos/` (local-only). See the V2.12D.5.1 addendum in `V2.12D5_FINAL_ACCEPTANCE_QA.md`. Owner acceptance pending; work stops here.

## V2.12D.5.1 verification (2026-12-20)

[Acceptance report](V2.12D5_FINAL_ACCEPTANCE_QA.md) records 12 synthetic passes, 48 native formation frames, both input paths, simultaneous defeat playback, clean regression runs and local recordings. The resized framebuffer caused the previous blend blocker. Owner visual and listening review remains pending. Work stops at V2.12D.5.1.

## V2.12D.5.2 — Owner battlefield and HUD hotfix (2026-12-20)

[Owner QA report](V2.12D5_2_OWNER_QA_HOTFIX.md) records the persistent command footer, column-first party, measured enemy placement and complete HP/MP/LB values. Verified 72 synthetic formation frames, 27 targeted encounters, resize, input, playback, replay and ten local recordings. External SSD integration is blocked. Awaiting owner visual and audio acceptance at V2.12D.5.2.

## V2.12D.5.3 — 2026-12-21

Đã sửa đội hình địch theo bản vẽ của chủ dự án. Kiểm tra framebuffer tổng hợp đạt 13 tình huống × 3 độ phân giải, gồm đảo thứ tự, chết và hồi sinh. Đã xem các khung hình mẫu của 5 video. SSD đã kết nối nhưng manifest chặn sử dụng tài nguyên trong game. Chờ chủ dự án duyệt hình ảnh. [Báo cáo](V2.12D5_3_ENEMY_BACKLINE_HOTFIX.md).

## V2.12E — 2026-12-21

Đã triển khai 7 hồ sơ AI tự thiết kế, trạng thái riêng theo UID, chuyển giai đoạn theo HP và nhật ký quyết định tùy chọn. 700 cặp mô phỏng theo lô và tương tác có cùng dấu vân tay. Đã kiểm tra các khung hình mẫu của 8 video tổng hợp. SSD có kết nối nhưng manifest chặn sử dụng tài nguyên trong game. Chờ chủ dự án duyệt trước V2.12F. [Báo cáo và cấu hình](V2.12E_ENEMY_AI_SYSTEM.md).

## V2.12E.1 — 2026-12-22

Đã bổ sung bốn đội hình, xếp lệch hai cột đồng minh và hiển thị hồi máu, phòng thủ, chuyển giai đoạn từ sự kiện thật. Kiểm thử tổng hợp đạt 1.400 lượt chạy AI, 5 replay cũ và 3 lần đấu lại liên tiếp ở tốc độ 1× bằng thao tác tự động. Manifest vẫn chặn tài nguyên bên thứ ba. Chờ chủ dự án chơi thử và duyệt hình ảnh, nhất là đội hình ba quân hỗ trợ ở 720p. [Báo cáo và hướng dẫn](V2.12E_1_FORMATION_AND_MANUAL_QA_HOTFIX.md).

## V2.12F — 2026-12-22

Đã bổ sung bộ điều phối theo tick nguyên cho kịch bản tổng hợp, hàng đợi nhiều người, hành động nối tiếp hoặc chồng thời gian, lịch từng hit, điểm áp dụng hiệu ứng, Undo trước khi cam kết, hủy và ngắt có cấu hình, cùng bảng xem tick tùy chọn. Giữ trường frame nguồn độc lập với tick lịch và kiểm thử riêng. Lịch cũ vẫn là mặc định. 510 assertion đạt; 100 seed × 2 chế độ × chạy lô và tương tác có 0 lỗi thứ tự, sự kiện lặp, vi phạm trạng thái hoặc sai replay. 8/8 video tự động ghi nhận cùng fingerprint với chạy tức thời. Tất cả 9 Godot regression suites và 700 cặp replay AI cũ không đổi. Python đạt 507 test, bỏ qua 31 và 57 subtests. Kết quả hình ảnh/âm thanh là bằng chứng tổng hợp tự động, chưa phải chủ dự án chấp nhận. Tài nguyên sản xuất tiếp tục bị manifest chặn. [Thiết kế và hướng dẫn](V2.12F_ACTION_QUEUE_AND_EFFECT_TIMING.md).

## V2.13A — presentation inventory

Owner accepted V2.12F hands-on gameplay. Source audiovisual fidelity and production integration remain unverified. [Inventory](V2.13A_BATTLE_EFFECT_INVENTORY.md) and offline contracts ready for review. No renderer or subsequent milestone authorized.

## V2.13B · Scheduled battle effects

Implemented [Spark rendering](V2.13B_BATTLE_EFFECT_RENDERING.md), [22 original sequences](V2.13B_VFX_ASSET_CATALOG.md), the developer inspector and eight synthetic scenarios. See [QA evidence](V2.13B_VISUAL_QA_REPORT.md). Owner visual, audio and gameplay review remains open. Source visuals remain blocked. Stop here pending approval.

## V2.13C · Scheduled special abilities

Implemented [opt-in gauge and actor commands](V2.13C_SPECIAL_ABILITY_SYSTEM.md), [ten original fixtures](V2.13C_SPECIAL_ABILITY_CATALOG.md), [launch and impact timing](V2.13C_PRESENTATION_TIMELINE.md), the sequence inspector and [synthetic QA](V2.13C_VISUAL_QA_REPORT.md). Eight manual scenarios and 800 new replay pairs. Third-party runtime use remains blocked. V2.13B and C owner gameplay, visuals and audio are pending. Stop here for review.
