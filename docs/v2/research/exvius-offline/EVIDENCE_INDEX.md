# V2.03 — Evidence Index

Registry máy đọc: `evidence_registry.json` (61 claims, cùng thư mục).
Query: `python3 tools/research/evidence_registry.py {validate|stats|query}`.

## Thống kê

| Status | Count |
|---|---:|
| SOURCE_CONFIRMED | 43 |
| DATA_SUPPORTED | 8 |
| DOCUMENTED | 5 |
| HYPOTHESIS | 1 |
| UNVERIFIED | 4 |
| UNAVAILABLE | 0 |

| Origin | Count |
|---|---:|
| offline_modified | 28 |
| mixed | 15 |
| original | 6 |
| community / community+authored / authored | 4 |
| owner | 2 |
| original+offline_modified | 1 |

## Claims then chốt (rút gọn)

### Architecture
- **ARCH-01** Exvius Offline = patched original GL v9.0.0 client +
  embedded Python engine, KHÔNG phải engine riêng. [SOURCE_CONFIRMED]
- **ARCH-03** Interception: smali `URL.openConnection` →
  `LocalGameBridge` → `LocalGameConnection` (Range file serve + Python
  dispatch). [SOURCE_CONFIRMED]
- **ARCH-05** Billing/Google login neutered at smali. [SOURCE_CONFIRMED]
- **ARCH-06** PC track: `server/` engine + `server_app` Rust/egui
  launcher. [SOURCE_CONFIRMED]
- **ARCH-07** JP track: Frida Gadget hooks + `local_connection.js`.
  [SOURCE_CONFIRMED]
- **ARCH-08** Protocol: 222 classes / 211 URLs, token-hóa.
  [SOURCE_CONFIRMED]
- **REV-01** Tag v0.1.93 → commit `34d9971…`; data r39 /
  2026.11.29.38 / minAppVersionCode 9132. [SOURCE_CONFIRMED]

### Offline services
- **SVC-02** Lapis replay farm; non-Lapis first-clear one-time;
  idempotency = mission-load→completion. [SOURCE_CONFIRMED]
- **SVC-03** Raid: shared budgets authored solo; personal math kept.
  [SOURCE_CONFIRMED]
- **SVC-04** CoW/Glory local score formulas (backend retired,
  disclaimed). [SOURCE_CONFIRMED]

### Battle
- **BAT-01** Combat in original client; server resolves
  lottery→group→parts→skills từ JP first-party tables; GL lacks
  BattleLotteryMstList → server-side resolution. [SOURCE_CONFIRMED]
- **BAT-02** Break tables never shipped → community defs, missing
  rejected. [SOURCE_CONFIRMED]
- **BAT-04** Damage formulas = HYPOTHESIS (client-internal, unverified
  vs retail → V2.04). [HYPOTHESIS]

### Gacha — sự thật then chốt
- **GACHA-01** "the rates are ours… transmitted, never shipped" —
  mọi rate/pool là authored/community. [SOURCE_CONFIRMED]
- **GACHA-02…07** provenance per-file: catalogue 273 banners (mixed),
  community 369 (fandom), standard identity shipped/pool authored,
  JP pools incomplete, authored file explicit, raid/ticket/box
  implemented. [SOURCE_CONFIRMED]
- **GACHA-09** Retail-accurate pity/guarantee: UNVERIFIED.
  [UNVERIFIED]

### Events
- **EVT-01/02** Vortex = archive browser; availability qua policy file
  + season selector; "missing events cannot be invented".
  [SOURCE_CONFIRMED]
- **EVT-03** Event content reconstructed đáng kể (restore_* scripts +
  generated JSONs). [DATA_SUPPORTED]
- **OWN-02** Event Center riêng là owner requirement — Vortex không
  thay thế. [DOCUMENTED]

### Data/assets/save
- **DATA-03** Overlay precedence CONFIRMED: cdn_overlay > cdn_root;
  patched MST .dat dưới bumped version. [SOURCE_CONFIRMED]
- **DATA-04** Row-level restored merge in-memory. [SOURCE_CONFIRMED]
- **DATA-07** Pack→table precedence: UNVERIFIED. [UNVERIFIED]
- **SAVE-01** JSON slots SCHEMA_VERSION=2, derived-never-stored,
  live/ephemeral/frozen. [SOURCE_CONFIRMED]
- **SAVE-04** Atomicity/corruption recovery: UNVERIFIED.
  [UNVERIFIED]
- **END-02** Dark Visions support: UNVERIFIED. [UNVERIFIED]
- **QUAL-02** 2 ndjson / 17 malformed lines — impact noted.
  [DATA_SUPPORTED]

## Cách dùng registry

```bash
python3 tools/research/evidence_registry.py stats
python3 tools/research/evidence_registry.py query --status UNVERIFIED
python3 tools/research/evidence_registry.py query --subsystem gacha --text rates
python3 tools/research/evidence_registry.py validate   # CI-friendly
```

Tests: `tests/research/test_evidence_registry.py` (14 tests — schema,
status honesty, uniqueness, pinned revision, gacha-rates claim,
validator negatives, query bounds).
