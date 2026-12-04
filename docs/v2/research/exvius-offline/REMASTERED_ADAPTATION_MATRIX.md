# V2.03 — FFBE Remastered Adaptation Matrix

**Reference:** exvius-offline @ `34d9971` vs owner requirements
**Legend:** PRESERVE / ADAPT / REDESIGN / NOT_APPLICABLE /
RESEARCH_REQUIRED — *không phải quyết định design cuối* (V2.05 phê duyệt).

| System | Original FFBE | Exvius Offline | Owner req | Khuyến nghị | Evidence | Open questions |
|---|---|---|---|---|---|---|
| Client architecture | Cocos2d-x + server | Patched client + Python engine | Godot độc lập | REDESIGN (không reuse client) | ARCH-01 | — |
| Protocol layer | HTTPS+crypto tới gumi | In-process Python, same crypto | Không cần | NOT_APPLICABLE | ARCH-03/08 | — |
| Account/auth | Google/PGS+billing | Disabled | Local game | REDESIGN (no auth) | SVC-01 | — |
| Player state | Server-authoritative | JSON slot, derived-never-stored | Offline save | ADAPT (schema+migration+atomic write) | SAVE-01 | corruption recovery |
| Unit stats/progression | Server+MST | MST-derived, restored-row merge | Full progression | PRESERVE data, ADAPT merge provenance | PROG-01/02, DATA-04 | per-field token map |
| Battle simulation | Client libgame.so | Original client (không reimplement) | Godot battle engine | RESEARCH_REQUIRED (V2.04) | BAT-01/04 | formulas chưa validate |
| Battle content | Server tables | JP battle-oracle chain resolved server-side | Enemy/battle data | PRESERVE chain + first-party tables | BAT-01/02 | GL lottery gap |
| Gacha pools/rates | Server-transmitted | **Authored/community — NOT retail** | SM01–SM04 | REDESIGN rates; ADAPT banner structure | GACHA-01…09 | retail rates unknown |
| Summon currencies | Lapis/tickets/FP/Gil | Same + cash→Lapis | SM03 | ADAPT economy sinks | SVC-05 | — |
| Events | Server windows | Vortex browser + policy file | EV01–EV10 Event Center | REDESIGN (Event Center riêng) | EVT-01…05, OWN-02 | per-event provenance |
| Raids | Shared HP server | Solo-authored shared budget | Raid events | ADAPT pacing, PRESERVE personal math | SVC-03 | — |
| King Mog | Server event | Data present, semantics partial | EV04 | RESEARCH_REQUIRED | V2.02 evidence | drop/exchange |
| Seasonal/anniversary | Server campaigns | season.py selector + login_calendar | EV06/EV07 | ADAPT curation layer | SVC-06 | — |
| Story/world | CDN content+server unlocks | Repaired explorations/movies/town maps | Story complete | ADAPT + provenance audit | STORY-01/02 | per-scenario fidelity |
| Endgame modes | Server modes | exvius_* modules, local scores | Arena/DV/CoW… | ADAPT data; REDESIGN local-score claims | END-01/02 | DV support? |
| Dark Visions | Server mode | UNVERIFIED | EV coverage | RESEARCH_REQUIRED | END-02 | module absent |
| Audio (ACB/USM) | CRI middleware | Native containers, không decode | Music/SFX | RESEARCH_REQUIRED (V2.08) | FMT-01 | codec research |
| Sprites/animation | CPK+native frames | cpk_extract + CSV metadata | Pixel-art pipeline | PRESERVE asset refs; ADAPT conversion | ASSET-01/02 | CGG bounds (154) |
| Vision Cards | Server+MST | F_VISION_CARD_MST + nv_vision_cards.json | VC progression | PRESERVE data | PROG-03 | coverage audit |
| Espers | Server+MST | UNVERIFIED module | Esper progression | RESEARCH_REQUIRED | — | — |
| Friends/social | Server | ffbe_friends.py exists | Single-player | NOT_APPLICABLE (likely) | DATA-? | depth unknown |
| Data distribution | CDN packs | 32-pack manifest + sha256 | Offline install | ADAPT pack format for Godot | DATA-01/06 | — |
| Overlay/patching | Server table versions | cdn_overlay>cdn_root + version bump + row merge | Content fixes | PRESERVE precedence pattern | DATA-03/04 | pack-level precedence |
| Save transfer | Server sync | SaveTransfer/Restart activities | PC save mgmt | ADAPT (export/import) | SAVE-02 | — |

## Tóm tắt khuyến nghị

- **PRESERVE (data/evidence):** battle-oracle chain, MST tables,
  banner identity, reward tuple grammar, derived-not-stored, overlay
  precedence, pack manifest format.
- **ADAPT (pattern):** season/selector mechanism, event policy file,
  solo-raid pacing principle, Lapis-farm idempotency (cải tiến),
  local-score disclaimer honesty, save schema versioning.
- **REDESIGN:** toàn bộ client/protocol/account layer; gacha rates
  (authored, không retail); Vortex → Event Center; cash→Lapis economy
  (optional).
- **NOT_APPLICABLE:** server endpoints, crypto interception, Frida
  hooks, CDN simulation.
- **RESEARCH_REQUIRED:** battle formulas (V2.04), Dark Visions,
  Esper, trust-master grants, per-event provenance, pack-level table
  precedence, CPK/ACB decode (V2.08).
