# V2.04 — Research Methodology

## Nguồn & thứ tự ưu tiên (theo milestone)

1. **Official docs/announcements** — không có public API docs; Square
   Enix không publish mechanics spec → hầu như không dùng được.
2. **Original shipped data** — aEnigmatic GL (`9572737`, 32 entries,
   121,093 records) + JP (`ea7d9fa`, 30 entries, 116,453) + DanUgore
   (`ce7d98a`, 32 entries, 23,949) + Elvlin rev39 ndjson (591 files,
   367 tables, 3,021,717 records) + DaddyRaegen assets.
3. **Community mechanics docs** — exvius.fandom.com/wiki/Mechanics
   (damage formula, chain caps, killers, crit), altema.jp (JP community
   worked examples), lyrgard/ffbeEquip (stat calc reference).
4. **V2.03 Exvius research** — phân biệt original vs adapted.

## Quy tắc evidence

- Mỗi mechanic trong `mechanics_registry.json` có 2 trục độc lập:
  `origin` (ORIGINAL_RULE / REMASTERED_ADAPTATION / CUSTOM_EXTENSION)
  và `verification` (VERIFIED / PARTIAL / UNVERIFIED / UNAVAILABLE).
- **VERIFIED** chỉ khi có shipped-data hoặc reproducible-observation
  evidence độc lập. ORIGINAL_RULE không tự động = VERIFIED.
- Community formula = PARTIAL cho tới khi cross-check với data.
- Nhiều nguồn dẫn cùng upstream evidence KHÔNG tính là xác nhận độc lập.
- Obfuscated field names (Elvlin tokens) không gán nghĩa.
- Không bypass auth/encryption; không copy third-party implementation.

## Tooling

- `tools/research/mechanics_registry.py` — validate/stats/query.
- `tests/research/test_mechanics_registry.py` — 12 tests.
- Inventory queries qua `inventory_cli.py` (bounded, không dump).

## Giới hạn

- FFBE có nhiều era (pre/post rework, GL vs JP) — một formula không
  áp cho mọi era; mỗi claim ghi `region_era`.
- Server-transmitted data (rates, some tables) không recoverable →
  UNAVAILABLE cho các giá trị đó.
