# Kế hoạch thu thập nguồn — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngày:** 2026-12-03  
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
| 4 | aEnigmatic/ffbe | GL | JSON dữ liệu cấu trúc (32 file) | Có (GitHub web) | MIT (mã nguồn) | Không bỏ quyền dữ liệu trò chơi |
| 5 | aEnigmatic/ffbe-jp | JP | JSON dữ liệu cấu trúc (30 file) | Có (GitHub web) | MIT (mã nguồn) | Không bỏ quyền dữ liệu trò chơi |
| 6 | lyrgard/ffbeEquip | GL + JP | Công cụ web lọc trang bị (processed data) | Có (GitHub web) | ISC (mã nguồn) | Không phải nguồn dữ liệu thô |

---

## 3. Ưu tiên thu thập

| Ưu tiên | Nguồn | Lý do |
|---------|-------|-------|
| 1 | Elvlin/exvius-offline | Primary gameplay and technical reference; dữ liệu gói (packs) có thể được giữ nguyên khi được phép; manifest `data/latest.json` liệt kê các pack với URL, SHA-256, kích thước |
| 2 | DaddyRaegen/ffbe_asset_dump | Tài sản trực quan (sprite, animation CSV, frame metadata) — nhưng ~3.6 GB, cần kiểm tra dung lượng trước khi tải |
| 3 | aEnigmatic/ffbe (GL) | JSON cấu trúc đầy đủ, 32 file, các danh mục quan trọng (units, skills, equipment, materia, limitbursts, summon, monster_ai, missions) — **ĐÃ ACQUIRE V2.01C** |
| 4 | aEnigmatic/ffbe-jp (JP) | Tương đương GL cho vùng JP — **ĐÃ ACQUIRE V2.01C** |
| 5 | DanUgore/ffbe_data | Dữ liệu 2018, snapshot lịch sử — **ĐÃ ACQUIRE V2.01C** |
| 6 | lyrgard/ffbeEquip | Công cụ tham khảo — repository tồn tại (5d1e23a) nhưng là processed data cho web app, không phải raw source |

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

**Thực tế V2.01C:**
- `content-local/sources/aenigmatic-gl/9572737/latest.json` (manifest)
- `content-local/archives/aenigmatic-gl/9572737/*.zip` (32 file JSON)
- `content-local/sources/aenigmatic-jp/ea7d9fa/latest.json` (manifest)
- `content-local/archives/aenigmatic-jp/ea7d9fa/*.zip` (30 file JSON)
- `content-local/sources/danugore/ce7d98a/latest.json` (manifest)
- `content-local/archives/danugore/ce7d98a/*.zip` (32 file JSON)
- `content-local/reports/v201c-schema-inspection.json` (schema report)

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
content-local/staging/

# Báo cáo cục bộ (có thể commit nếu là tài liệu)
# content-local/reports/*.md  (tùy chọn, commit nếu là báo cáo tài liệu)
```

Không bao giờ commit kho lớn bên thứ ba, nhị phân trò chơi gốc, tài nguyên bị giới hạn, hoặc dữ liệu trò chơi được bảo vệ vào kho Git công khai.

---

## 7. Trạng thái dung lượng ổ đĩa (2026-12-03)

- Ổ hệ thống: 229G tổng, 185G đã dùng, **44G còn trống** (81%).
- V2.01B Elvlin: ~21.57 GB downloaded + ~22.94 GB extracted.
- V2.01C aEnigmatic GL: 133.86 MB downloaded.
- V2.01C aEnigmatic JP: 92.98 MB downloaded.
- V2.01C DanUgore: 68.75 MB downloaded.
- Tổng V2.01C: ~295.6 MB downloaded.
- Dung lượng đủ cho các batch tiếp theo, nhưng cần kiểm tra trước khi tải DaddyRaegen/ffbe_asset_dump (~3.6 GB).

---

## 8. Kết quả V2.01C — Global/Japan Structured Data Acquisition

### Nguồn đã acquire

| Nguồn | Revision | Region | Files | Download Size | Verified | Manifest SHA-256 |
|-------|----------|--------|-------|---------------|----------|------------------|
| aEnigmatic/ffbe | 9572737 | GL | 32 | 133.86 MB | 32/32 | 6b7a708b1da3af559e572cfb4541dae995afa5bb645026bc0cecae21c604648b |
| aEnigmatic/ffbe-jp | ea7d9fa | JP | 30 | 92.98 MB | 29/30 (1 dup) | 2d6aa5b59e377b0fe76eb188bed03cb07bff4bea89627695a9e7a27f65da1c9b |
| DanUgore/ffbe_data | ce7d98a | GL+JP | 32 | 68.75 MB | 32/32 | 265eeb42fe9e1627e046e5e98292fa7fcde438d0ca0c73d7c1f82066f65cf21a |

**Tổng cộng:** 94 files, ~295.6 MB, 100% SHA-256 verified.

### Danh mục dữ liệu (aEnigmatic)

| Danh mục | GL Records | JP Records | Schema |
|----------|------------|------------|--------|
| Units | 1,751 | 1,683 | Dict[key=unit_id] |
| Equipment | 4,275 | 3,715 | Dict[key=equip_id] |
| Skills (Ability) | 28,212 | 27,051 | Dict[key=skill_id] |
| Skills (Magic) | 491 | 463 | Dict[key=skill_id] |
| Skills (Passive) | 15,809 | 14,142 | Dict[key=skill_id] |
| Limit Bursts | 3,584 | 3,386 | Dict[key=lb_id] |
| Monster Skills | 19,432 | 17,926 | Dict[key=skill_id] |
| Monster Skillsets | 5,187 | 5,305 | Dict[key=set_id] |
| Monster AI | 2,778 | 2,490 | Dict[key=ai_id] |
| Materia | 1,675 | 1,599 | Dict[key=materia_id] |
| Items | 4,729 | 3,851 | Dict[key=item_id] |
| Vision Cards | 339 | 252 | Dict[key=vc_id] |
| Summons | 20 | 21 | Dict[key=summon_id] |
| Summon Boards | 20 | 21 | Dict[key=board_id] |
| Missions | 17,915 | 17,924 | Dict[key=mission_id] |
| ... (27 categories total) | | | |

### Danh mục dữ liệu (DanUgore — 2018 snapshot)

| Danh mục | GL Records | JP Records | Ghi chú |
|----------|------------|------------|---------|
| Units | 269 | 1,115 | Historical coverage limited |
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
| Enhancements | 0 | 151 | GL nearly empty |
| Beasts | 6 | 16 | |
| Summon Boards | — | 16 | GL missing |
| Color Rewards | 3 | 2 | |
| Important | 4 | 22 | |

### So sánh chéo (Cross-Source Overlap)

| So sánh | Units | Equipment | Skills (Ability) | Monster Skills |
|---------|-------|-----------|------------------|----------------|
| aEnigmatic GL ∩ DanUgore GL | 114 / 1,751 (6.5%) | 261 / 4,275 (100%) | 319 / 28,212 (1.1%) | 502 / 19,432 (2.6%) |
| aEnigmatic JP ∩ DanUgore JP | 394 / 1,683 (23.4%) | 934 / 3,715 (100%) | 4,132 / 27,051 (15.3%) | 4,323 / 17,926 (24.1%) |

**Quan trọng:**
- DanUgore là snapshot 2018; aEnigmatic là dữ liệu mới hơn. Overlap thấp ở GL phản ánh sự khác biệt thời gian.
- Equipment overlap 100% (DanUgore subset của aEnigmatic).
- **KHÔNG gộp GL và JP records chỉ vì ID trùng** — bảo toàn provenance từng nguồn.
- **KHÔNG overwrite** bản ghi gốc bằng giá trị từ nguồn khác.

### So sánh với Elvlin (rev 39)

| Elvlin Table | Records | Schema |
|--------------|---------|--------|
| F_UNIT_MST | 3,665 | ndjson, field name hashed (vd: "3HriTp6B"=unit_id) |
| F_EQUIP_ITEM_MST | 4,327 | ndjson, field name hashed |
| F_ABILITY_MST | 46,943 | ndjson, field name hashed |
| F_MONSTER_SKILL_SET_MST | ~ | ndjson |
| F_LIMITBURST_MST | ~ | ndjson |
| ... (100+ tables) | | |

- Elvlin dùng field name obfuscated (random strings), cần mapping schema riêng.
- Không gộp tự động với aEnigmatic/DanUgore do schema khác biệt hoàn toàn.
- Elvlin chứa dữ liệu gacha (F_GACHA_STORE_MST, F_GACHA_DETAIL_EXTRA_MST), banner, event — cần research riêng cho SM02/EV01.

### lyrgard/ffbeEquip
- Repository tồn tại tại https://github.com/lyrgard/ffbeEquip (commit 5d1e23a).
- Là **web application** (JavaScript/Node.js), không phải raw data source.
- `static/GL/data.json` (1.87 MB) và `static/JP/data.json` (1.27 MB) là **processed/aggregated data** cho web UI.
- Không acquire dưới V2.01C. Ghi nhận như reference tool trong SOURCE_ACQUISITION_PLAN.

### Summons.json — Not Historical Gacha
- aEnigmatic summons.json: 20 (GL) / 21 (JP) entries với keys '1'..'20'.
- Mỗi entry: `{names, image, icon, skill, color}` — định nghĩa summon base (esper), **KHÔNG** phải historical gacha banners.
- Historical gacha banners cần evidence riêng (Elvlin F_GACHA_STORE_MST, F_BANNER_MST, hoặc nguồn khác).

---

## 9. Cổng thoát

- Tất cả 3 nguồn chính đã được acquire, verified (SHA-256), và cataloged.
- Manifest, journal, registry cập nhật.
- Schema inspection report: `content-local/reports/v201c-schema-inspection.json`.
- Cross-source comparison documented.
- Backup V2.01C: snapshot `fa489e71`, remote commit `3756b0c8`, verified OK.
- Tests: 66/66 acquisition, 30/30 backup — all passed.
- Dung lượng ổ đĩa: 44 GB free (> 20 GiB minimum).
- **Không bắt đầu V2.01D, normalization, hoặc gameplay implementation.** Chờ phê duyệt chủ sở hữu cho V2.02.

---

## 10. Kết quả V2.01D — DaddyRaegen/ffbe_asset_dump

| Chỉ số | Giá trị |
|--------|---------|
| Nguồn | DaddyRaegen/ffbe_asset_dump |
| Revision | `f82d603c90ec799f539280267d3af7589c79f117` |
| Phương pháp | git clone (persistent: `content-local/archives/daddyraegen/f82d603/`) |
| Quyền | local_acquisition approved; runtime_usage/redistribution blocked |
| Manifest | `content-local/sources/daddyraegen/manifest.json` |

## 11. Kết quả V2.01E — Asset Integrity & Coverage

### 11.1 Toàn vẹn Git tree

- `git ls-tree -r` tại pinned revision: **148,131 entries**.
- Persistent copy sau khôi phục: **148,131/148,131 verified OK** (blob SHA-1), 0 missing, 0 extra, 0 mismatch.
- 64,209 file đã khôi phục (64,207 zero-byte/corrupt + 2 dotfile); SHA-256 manifest: `content-local/sources/daddyraegen/f82d603-integrity.json`.
- Công cụ: `tools/inventory/verify_checkout.py`.

### 11.2 Coverage matrix (asset availability)

| Nhóm nội dung | Trạng thái | Evidence |
|---------------|-----------|----------|
| Unit sprites + animation CSV + frame tables | AVAILABLE | unit_animated 4,035 PNG; unit_animated_csv 53,450 CSV; catalog refs 65,376 OK |
| Unit illustrations + icons | AVAILABLE | 3,952 + 3,953 files, non-empty |
| Monster assets | AVAILABLE | monster_animated 3,729; monster_animated_csv 13,604; monster_icon 3,599 |
| Vision Cards (sprite/CSV/frame/bg/icon/item) | AVAILABLE | vc_* dirs đầy đủ; catalog 360 VCs, 1,080 refs OK |
| Backgrounds | AVAILABLE | battle_bg 4,007; town 93; world 33; vc_bg 6 |
| Equipment & item icons | AVAILABLE | equip 2,968; items 9,826; global_equipment 1,135; global_items 1,038 |
| Abilities/emblems/materia/chain | AVAILABLE | abilities 480; emblems 472; materia 272; chain_ability 61; global_* đầy đủ |
| GIF previews | AVAILABLE (preview only) | animated_gifs 37,968 — không phải animation input |
| Regional ID collisions (11) | VERIFIED | unit_identity_decisions.json; assets tồn tại cho cả 11 ID |
| Event/gacha/story tables (Elvlin) | PARTIAL→AVAILABLE | F_GACHA_*, F_STORY_*, F_BANNER_MST, F_MAP_* decoded; schema chưa map |
| Audio (music/SE) | PARTIAL | 757 .acb + .cpk bundles; chưa decode CRI |
| UI assets | PARTIAL | PNG previews + CPK bundles; CPK chưa extract |
| Step-up summon / pity mechanics | UNVERIFIED | không thấy table riêng; có thể nằm trong F_GACHA_* records |
| Raid event mapping | UNVERIFIED | pack quest-raid-event-data-r36 có mặt; table mapping chưa xác định |
| spriters-resource.com sprites | ACCESS_BLOCKED | HTTP 403 — access failure only, NOT a rights determination; rights status UNRESOLVED |

### 11.3 Supplemental sources

| Nguồn | Vai trò | Quyết định |
|-------|---------|-----------|
| lyrgard/ffbeEquip | processed web data | REFERENCE_ONLY — không acquire |
| dsxragnarok/FFBE-sprite-sheet-assembler | sprite sheet assembly tool | REFERENCE_ONLY — không acquire (không gap) |
| DaddyRaegen catalogs/reports | đã có trong repo | AVAILABLE (rev f82d603) |
| Elvlin rev39 | primary data packs | AVAILABLE (32/32 verified) |
| aEnigmatic GL/JP | structured JSON | AVAILABLE (verified V2.01C) |
| DanUgore | 2018 snapshot | AVAILABLE (verified V2.01C) |

**Kết luận:** không cần acquire thêm nguồn trong V2.01E — mọi gap còn lại là schema/format (CPK, ACB, obfuscated fields), không phải thiếu nguồn.

## 12. Kết quả V2.01F — Final Verification & Exit Gate

### 12.1 Năm provider — trạng thái xác minh cuối

| Provider | Revision | Persistent path | Kết quả |
|----------|----------|-----------------|---------|
| Elvlin/exvius-offline | 39 (2026.11.29.38) | `content-local/archives/elvlin/39/` + `content-local/extracted/elvlin/39/` | 32/32 archives SHA-256 OK (21,566,251,786 B); extraction 18,090/18,090 members khớp (0 missing/extra/size-mismatch/duplicate) |
| aEnigmatic/ffbe (GL) | 9572737 | `content-local/archives/aenigmatic-gl/9572737/` | 32/32 verified, 140,366,757 B |
| aEnigmatic/ffbe-jp (JP) | ea7d9fa | `content-local/archives/aenigmatic-jp/ea7d9fa/` | 29 verified + 1 deduplicated (`summons_stat_patterns` ≡ GL digest) = 30/30 logical, 97,493,968 B |
| DanUgore/ffbe_data | ce7d98a | `content-local/archives/danugore/ce7d98a/` | 32/32 verified, 77,374,418 B |
| DaddyRaegen/ffbe_asset_dump | f82d603c90ec799f539280267d3af7589c79f117 | `content-local/archives/daddyraegen/f82d603/` | 148,131/148,131 Git tree entries (blob SHA-1); SHA-256 inventory đầy đủ 148,131 files / 3,596,307,289 B |

Recovery độc lập: mọi dataset đều recover được từ pinned upstream mà không cần `/tmp` (DaddyRaegen cần Git objects — blobless clone `/tmp/dr_recover/repo` chỉ là accelerator, pinned rev public).

### 12.2 Asset relationship validation (V2.01F)

- Catalog refs: 7,941 entries → **77,651 unique asset paths: 0 missing, 0 empty**.
- Images: **16,228 header-validated, 0 invalid**.
- Animation CSVs: **61,422 checked — 61,268 ok**; 154 `frame_bounds_unresolved` (ghi nhận cho V2.08 format research, không phải corrupt — chủ yếu biến thể monster_cgg).
- 11 cặp GL/JP `regional_collision`: asset sets riêng biệt, đầy đủ, tồn tại.
- `unresolved_asset_only`: 21 unit IDs — gap đã biết, ghi nhận.

### 12.3 Trạng thái 5 lớp cho mỗi nhóm nội dung

| Nhóm | Acquisition | Schema | Semantic | Runtime | Redistribution |
|------|:-----------:|:------:|:--------:|:-------:|:--------------:|
| Units/forms/skills | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Equipment/items/materia/VC | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Monsters/AI/combat/LB | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Story/dialogue/missions/maps | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Events/collabs | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Gacha/pools/tickets | VERIFIED | PARTIAL | UNVERIFIED (step-up/pity) | BLOCKED | BLOCKED |
| Raids/King Mog/Trials/DV/CoW | VERIFIED | PARTIAL | PARTIAL | BLOCKED | BLOCKED |
| Audio/UI (CPK/ACB) | VERIFIED (bundles) | UNVERIFIED | UNVERIFIED | BLOCKED | BLOCKED |

VERIFIED = toàn vẹn acquisition (checksum/inventory). Schema/Semantic là các milestone sau. Runtime & redistribution vẫn BLOCKED độc lập.

### 12.4 Quyết định coverage cuối

- Không acquire thêm nguồn; mọi gap còn lại là format/schema research (CPK/ACB decode, cgg record layout, step-up/pity/raid mapping, obfuscated fields).
- Không claim toàn bộ nội dung FFBE gốc đã được khôi phục — chỉ phạm vi acquisition đã định.
