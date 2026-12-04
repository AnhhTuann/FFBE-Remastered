# V2.03 — Content Manifest, Overlay & Asset Loading Research

**Reference:** exvius-offline @ `34d9971`
**Evidence:** DATA-01…07, FMT-01/02, ASSET-01…03

## 1. Content manifest & install

- `data/latest.json` = `update/latest.json` (cùng nội dung): schema 1,
  revision 39, version 2026.11.29.38, minAppVersionCode 9132, **32 packs**
  mỗi pack `{id,url,size,unpackedSize,sha256}` trỏ GitHub release assets.
- Fresh install ~21.4 GB data; ~25 GB free advised; incremental update
  qua `DataUpdates.java` — app check manifest khi online, skip khi
  offline, download nền, install sau restart; data tái dùng qua app
  updates (SOURCE_CONFIRMED).
- Pack URLs trỏ nhiều release tags khác nhau (v0.1.0…v0.1.92) — packs
  immutable per release, manifest chỉ đổi version/checksum.

## 2. Overlay precedence — đã chứng minh trong code

**DATA-03 (SOURCE_CONFIRMED):**

- `ffbe_state.py:432`: `cdn_overlay` checked **BEFORE** `cdn_root` khi
  serve client files → overlay wins.
- `ffbe_config.py`: patched MST `.dat` copies phục vụ dưới **version
  number bumped** (vd `F_DEFINE_MST=227`, `F_TEXT_DUNGEON_NAME=224`)
  vì same-token fallback sẽ trả shipped bytes sai. Version registry
  = client `shared_prefs/gamedata.xml` (`keyF_*` entries).
- `push_client_cache.py`: device-side cache push — original cache
  bytes preferred khi cả hai tree có cùng path; overlay sau cùng;
  `gamedata.xml` merge có backup checksum.

**DATA-04 (SOURCE_CONFIRMED):** row-level merge — `restored_master`
rows append vào ndjson in-memory khi identity key absent.

**DATA-07 (UNVERIFIED):** pack→table provenance: 32 packs extract vào
cây `mst_decoded`/`text_decoded` phẳng; manifest không khai báo
per-table winning instance → overlay precedence giữa các *packs* chưa
được chứng minh bằng manifest (chỉ chứng minh cho cdn file serving).
Filename suffix `-r24…r39` **không đủ** để suy ra precedence (theo đúng
yêu cầu milestone).

## 3. Asset loading

- `cpk_extract/` = art by basename; `BANNER_ART_ROOTS/AREA_ART_ROOTS/
  BUTTON_ART_INDEX` build once bằng basename index (SOURCE_CONFIRMED).
- `client/files/` = CDN root giả lập; `LocalGameConnection` serve GET/
  HEAD với **HTTP Range** (206/416) — client stream asset như CDN thật.
- `game-assets.apk`: original `assets/` repack (bỏ audience_network,
  helpshift, api keys) mount qua `GameAssets` trên cùng AssetManager;
  Cocos asset-path getter redirect tới archive này.
- JP track: Frida hooks — plate-swap (unit plates), LB/SLB CG
  pre-fetch qua `libc::system curl` + JNI dialog fallback.
- Native cache dirs (`mst/`, `common_lang/`, `homeMarquee/`,
  `en/sd/static_banner/`) được bind làm CDN_ROOT khi hiện diện —
  art native của client được tái dùng trực tiếp.

## 4. Formats (FMT-01/02)

- MST `.dat` versioned `Ver<rev>_<token>.dat`; localized_texts `.dat`;
  CPK/ACB/AWB/USM native containers; ndjson decoded mirrors với
  obfuscated tokens; JP battle oracle ndjson (first-party decoded).
- V2.02 inventory: 7,544 CPK (16.3 GB), 757 ACB (2.26 GB), 1,305 SSBP,
  479 utf8 prepared tables — engine đọc ndjson/text, client đọc native.

## 5. Malformed ndjson impact (QUAL-02)

2 files / 17 malformed lines trong `quest-raid-event-data-r36/
static/text_decoded/`: `F_TEXT_EXCHANGE_SHOP_ITEM.ndjson` (16),
`F_TEXT_SHOP.ndjson` (1). Engine loaders dùng per-line `json.loads` —
một dòng hỏng sẽ raise nếu không bọc try; hầu hết `_load_ndjson` paths
đọc trực tiếp → **impact tiềm ẩn crash khi load 2 bảng này**, trừ khi
pack đó không nằm trong MST_DIR phục vụ. Ghi nhận; source giữ nguyên.
