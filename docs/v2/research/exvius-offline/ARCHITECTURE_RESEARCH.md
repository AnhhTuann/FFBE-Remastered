# V2.03 — Exvius Offline Architecture Research

**Reference:** https://github.com/Elvlin/exvius-offline @ tag `v0.1.93`
(commit `34d997151f8c5cd7c66c8b66bf9efc045f18ba25`, Android build 9133,
data revision 39 / version 2026.11.29.38)
**Local checkout:** `content-local/research/exvius-offline/src` (sparse:
`source/`, `release/`, `update/`, `data/`, `README.md`)
**Evidence:** `evidence_registry.json` (ARCH-01…08, REV-01)

---

## 1. Kết luận chính

Exvius Offline **không phải game engine riêng**. Nó là:

> Original FFBE Global v9.0.0 APK (Cocos2d-x, `libgame.so`) được patch
> offline + một **Python engine nhúng** trả lời toàn bộ request của client.

Ba track adaptation cùng tồn tại trong repo:

| Track | Target | Cơ chế | Trạng thái |
|---|---|---|---|
| `exvius/` + `memorial/android` | GL v9.0.0 APK (release product) | apktool smali patch + Chaquopy Python | v0.1.93 release |
| `memorial/` | JP client `com.square_enix.ffbejpn` | Frida Gadget 17.24.3 native hooks + JS bridge | research/alt track |
| `server/` + `server_app/` | Owned client trên PC | Python engine + Rust/egui launcher, custom CA | parallel product |

## 2. Kiến trúc thành phần (GL release)

```
┌─ Original FFBE v9.0.0 client (Cocos2d-x, libgame.so) ─────────────┐
│  smali patched: URL.openConnection -> LocalGameBridge            │
│  neutered: GooglePlayLapis, PlayGamesLogin, GoogleLogin, billing │
│  text overrides: network-error -> "Loading local game data"       │
└──────────────┬────────────────────────────────────────────────────┘
               │ HttpURLConnection (in-process, no socket)
┌──────────────▼────────────────────────────────────────────────────┐
│ Java bridge (memorial/android/.../com/exvius/local)               │
│  LocalGameProvider (ContentProvider init)                         │
│  LocalGameBridge -> LocalGameConnection                           │
│   - GET/HEAD: local file serve w/ HTTP Range (asset streaming)    │
│   - else: LocalGameBridge.request(method,path,body,headers)       │
└──────────────┬────────────────────────────────────────────────────┘
               │ Chaquopy JNI
┌──────────────▼────────────────────────────────────────────────────┐
│ Python engine (server/ modules, packaged via exvius_pack)         │
│  android_game.py: binds MST_DIR/TEXT_DIR/ART_ROOT/CDN_ROOT/       │
│    CDN_OVERLAY/VERSION_TABLE_XML; LocalGame.request() dispatch    │
│  player_state.py: canonical player (SCHEMA_VERSION=2, JSON slot)  │
│  ffbe_player/ffbe_gacha/ffbe_banner/exvius_*: reply projections   │
│  ffbe_crypto.py: request decrypt/encrypt (original scheme)        │
└──────────────┬────────────────────────────────────────────────────┘
               │ reads
┌──────────────▼────────────────────────────────────────────────────┐
│ Data root (FFBE_DATA contract, data_paths.py)                     │
│  mst_decoded/  text_decoded/  cpk_extract/  client/files (CDN)    │
│  client/shared_prefs/gamedata.xml  overlay/  state/               │
└───────────────────────────────────────────────────────────────────┘
```

## 3. Bằng chứng chính

- **ARCH-01/02** (SOURCE_CONFIRMED): `source/README.md` — build dùng
  "verified original Global v9.0.0 APK" SHA-256 `955deacf…`; Java 11,
  Python 3.10, Node, Android SDK 33, Gradle 7.6.4, Chaquopy 16.1.0,
  apktool 3.0.3, Frida Gadget 17.24.3 (arm64). Original binaries/keys
  không nằm trong repo.
- **ARCH-03** (SOURCE_CONFIRMED): `LocalGameConnection.java` —
  `connect()` no-op; dispatch khi client đọc response; GET/HEAD →
  `localFile()` + Range support (206/416); còn lại →
  `LocalGameBridge.request()`.
- **ARCH-05** (SOURCE_CONFIRMED): `exvius/android_offline.py` —
  `replace_method` viết lại smali: `GooglePlayLapis.onCreate`,
  `PlayGamesLogin.init/signIn/getToken/isSignedIn`, `GoogleLogin.init`
  → no-op/empty; `OFFLINE_TEXT` map đổi thông báo network-error.
- **ARCH-08** (SOURCE_CONFIRMED): `endpoints.json` — 222 request
  classes, 211 distinct URLs, mỗi class có `request_id`, `encode_key`,
  `url`, `url_token` (token hóa, vd `/actionSymbol/7gAGFC4I.php`).
- **DATA-02** (SOURCE_CONFIRMED): `data_paths.py` — contract
  `FFBE_DATA`/`--data`; ENGINE_VERSION=0.1.4, CONTRACT_VERSION=1.

## 4. Ngôn ngữ & thành phần

- **Client:** Cocos2d-x C++ (`libgame.so`), Java smali layer, assets/
  APK resources.
- **Engine:** Python 3 (~35 modules server/, ~207 .py toàn source/,
  ~23.7k LOC riêng server/).
- **Android glue:** Java (Chaquopy), Gradle.
- **JP track:** Frida JS (`frida_script.js` 626 dòng, `local_connection.js`).
- **PC track:** Rust/egui (`server_app`), Python engine chung.
- **Build scripts:** Python + PowerShell (`build_distribution.ps1`).

## 5. Nhận định cho FFBE Remastered

- Client gốc **giữ nguyên toàn bộ battle/progression/gacha UI và phần
  lớn game logic**; server chỉ trả lời protocol + cung cấp content.
  → Exvius Offline **không phải** evidence rằng FFBE mechanics được
  reimplement đúng; nó là evidence về *protocol surface* và *data needs*.
- Với Godot remaster, ta **không thể** tái dùng client này; mọi mechanics
  phải được reconstruct từ data + docs (V2.04+).
- Giá trị tham khảo cao nhất: (a) protocol/endpoint map, (b) content
  repair provenance, (c) save-state schema design, (d) data-root/overlay
  precedence pattern, (e) honest recovered-vs-authored labeling.

## 6. Unresolved

- Frida track (memorial) battle/save coverage vs GL track: chưa so sánh.
- Một số `docs/notes/*` được tham chiếu trong docstrings nhưng không nằm
  trong sparse checkout (nằm ở workspace tác giả) → nhiều claim chi tiết
  chỉ verify được qua code, không qua note gốc.
