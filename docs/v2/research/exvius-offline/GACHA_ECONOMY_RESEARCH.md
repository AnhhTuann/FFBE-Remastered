# V2.03 — Gacha & Economy Research (HIGH PRIORITY)

**Reference:** exvius-offline @ `34d9971`
**Evidence:** GACHA-01…09, OWN-01
**Owner requirements:** SM01–SM04 (bắt buộc preserve)

## 1. Sự thật quan trọng nhất (GACHA-01, SOURCE_CONFIRMED)

`ffbe_gacha.py` docstring nguyên văn:

> "**the rates are ours.** They were transmitted, never shipped, so
> nothing in this module is recovered data unless the docstring says so"

→ **Toàn bộ rates/pools của Exvius Offline là AUTHORED hoặc
community-sourced**, không phải retail data. Banner identity (id, title,
description, art) một phần SHIPPED; phần còn lại ghi rõ nguồn.

## 2. Phân tầng provenance (per-file `_meta`)

| File | Nội dung | Phân loại |
|---|---|---|
| `gacha_catalogue.json` | 275 source gacha IDs → 273 banners; campaign names/dates/featured/art có recorded sources; ID↔campaign assignment là local | mixed |
| `gacha_community.json` | 369 banners từ exvius.fandom.com API; simulator pools khi preserved, era rate tables otherwise | community |
| `gacha_standard.json` | Standard families (SW-75): identity SHIPPED; tab/cost/pool/rates/window/detail-id/art = AUTHORED | mixed |
| `gacha_original_jp.json` | JP-only specials + translated artwork; `source_complete_original_pools=false` | mixed |
| `gacha_authored.json` | "AUTHORED -- NOT RECOVERED" synthetic content | authored |
| `gacha_named.json` | Named banners từ original GL art + recovered wiki art + JP translations | mixed |
| `gacha_raid.json` | Raid coin-summon offers (item-kind cost, is_coin) | mixed |
| `gacha_campaigns.json` | Campaign-scoped view: evergreen standard + one period; no new data | selection |
| `gacha_ticket_batches.json` | User-authorized batching of one-ticket offers; per-banner historical eligibility NOT asserted | mixed |

## 3. Cấu trúc triển khai (SOURCE_CONFIRMED)

- `ffbe_gacha.py` (~913 dòng): `all_banners()`, `serve_gacha`,
  `serve_gacha_info`, pool/cost grammar, server-authoritative pull.
- `gacha_rates.py`: Drop Rates WebView HTML sinh server-side; chance
  per draw = rate/total; names qua `F_TEXT_ITEM_NAME`,
  `F_TEXT_IMPORTANT_ITEM_NAME`, `unit_name()`.
- `gacha_box.py`: finite raid boxes — sampled **without replacement**
  qua native box screens; detail_id = `banner.id*10 + index + 1`.
- `raid_summon.py` + `raid_summon_offers/links.json`: coin summons,
  single & batch quantity-selectable; batch detail ids offset
  `1_000_000_000 + primary` để không đụng box/step ids.
- `exvius_gacha_select.py`: selection-list banners (chọn unit/prism).
- `ffbe_banner.py`: home marquee `sgHomeMarqueeInfoResponse` —
  100% server-authoritative; client fetch từng banner row's own URL;
  expired rows không download (`getNowUnixTime` check trong
  `sgHomeMarqueeManager`).
- `exvius_offline.py`: profile env — `GACHA_CATALOGUE/GACHA_COMMUNITY/
  GACHA_STANDARD/GACHA_ONLY/GACHA_CAMPAIGN`; season groups
  Standard/Season1-4/Collab; tabs Rare/Standard/Limited Time.

## 4. Mapping sang SM01–SM04

| Req | Exvius Offline evidence | Đánh giá cho remaster |
|---|---|---|
| SM01 standard/ticket/EX/FP pools | Shipped banner identity + authored pools; ticket batches, EX picker implemented | ADAPT: cần rates riêng |
| SM02 limited/step-up/guaranteed/pity | Step-ups/guarantees "kept where original details known; some campaign details use replacements" (README) | RESEARCH_REQUIRED: không retail-verified |
| SM03 lapis/gil/tickets/energy | Lapis farm replay; cash bundles→Lapis; FP exchange; NRG derive | ADAPT |
| SM04 duplicate/exchange/token shops | Exchange shop tables trong data; gacha_box without-replacement; trust_exchange.json | ADAPT |

## 5. Cảnh báo cho remaster

- **Không copy** rates/pools của Exvius Offline và trình bày như "origi
  nal FFBE" — chúng là authored/community. Mọi rate trong remaster phải
  hoặc recovered từ nguồn first-party, hoặc explicitly authored với
  nhãn riêng.
- "Season 1–4 / Collab" grouping là **UI grouping của Elvlin**, không
  phải cấu trúc dữ liệu gốc → không adopt làm mandatory design
  (theo yêu cầu milestone).
- Banner art: một phần original GL art, một phần recovered wiki art,
  JP specials translated — provenance per-banner trong `_meta`/`source`.
- Pity thresholds: **không tìm thấy** claim nào retail-accurate →
  UNVERIFIED (GACHA-09).
