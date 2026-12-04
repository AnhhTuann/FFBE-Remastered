# V2.03 — Research Gaps & Future Milestone Assignment

Các khoảng trống được gán milestone cụ thể; không claim vượt evidence.

## Gán cho V2.04 (Original FFBE mechanics validation)

| Gap | Evidence hiện có | Cần làm |
|---|---|---|
| Damage formulas (phys/mag/hybrid/fixed, elements, resists, imperils, breaks, status, chain, multi-hit, multicast, LB, Brave Shift, leader skills, field effects, morale, esper) | BAT-04 HYPOTHESIS — client-internal, chưa validate | Reconstruct từ libgame.so analysis + first-party tables + community docs có trích dẫn; KHÔNG dùng generic formulas |
| Turn order / AI semantics | AiID → F_MONSTER_SKILL_MST chain | Decode action definitions |
| Trust Master / Super Trust Master grants | trust-reward-ids packs | Trace server grant path |
| Latent abilities, ability enhancement | Tables exist (aEnigmatic/DanUgore) | Field mapping audit |

## Gán cho V2.05 (GDD / design approval)

| Gap | Ghi chú |
|---|---|
| Event Center design | EV01–EV10 owner requirements; Vortex chỉ là reference |
| Gacha rates/pity | Không retail-verified ở bất kỳ nguồn nào → phải authored + labeled hoặc tìm first-party evidence |
| Season grouping | Elvlin grouping không mandatory |
| Custom content namespace (EV10) | Owner-only scope |

## Gán cho V2.06 (database architecture)

| Gap | Ghi chú |
|---|---|
| Canonical schema | V2.02 index là research index, không phải runtime DB |
| Regional identity merge rules | 11 collision pairs + 21 unresolved IDs |
| Pack→table precedence resolution | DATA-07 UNVERIFIED — cần manifest-level evidence hoặc accept overlay-only |

## Gán cho V2.07 (normalization)

| Gap | Ghi chú |
|---|---|
| Obfuscated field semantics | Elvlin tokens chưa map; aEnigmatic/DanUgore native names một phần |
| GL/JP row-level merge rules | DATA-04 pattern tham khảo |
| Broken reference resolution | 1+1 heuristic suspects (V2.02) |
| Malformed ndjson handling | 17 lines — quyết định skip/fix policy |

## Gán cho V2.08 (asset processing)

| Gap | Ghi chú |
|---|---|
| CPK/ACB/USM decode | 7,544 CPK + 757 ACB presence-only |
| CGG frame bounds | 154 unresolved CSVs |
| Full image validation | Mới header-level |
| Skill effects / UI textures mapping | cpk_extract provenance |

## Gán cho V2.09+ (gameplay implementation)

| Gap | Ghi chú |
|---|---|
| Dark Visions support | END-02 UNVERIFIED — test runtime hoặc trace endpoints |
| Esper progression | Chưa thấy module |
| Friends/social scope | `ffbe_friends.py` depth unknown — likely NOT_APPLICABLE |
| Anti-cheat/idempotency | Exvius nonce limitation → remaster cần tokens |
| Clock-cheat policy | Local-time reliance — quyết định design |

## Storage recommendations (report-only, không xóa gì)

- `content-local/research/exvius-offline/src` ≈ 908 MB (gồm release APKs
  ~353 MB + source ~287 MB + packs nhỏ). APKs có thể re-download từ
  release page nếu cần reclaim ~350 MB; source cần cho audit trail.
- `animated_gifs/` 1.5 GB là derived previews — candidate nén/archive
  nếu disk pressure (không xóa ở V2.03).
- Inventory DB 125 MB regenerate được — không cần backup remote.
