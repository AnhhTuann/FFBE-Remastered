# FFBE Remastered — Game Design Document (V2.05)

**Status:** DRAFT — pending owner approval. Nothing here is final
balance or approved design unless marked OWNER_CONFIRMED.

## Vision

Standalone offline single-player RPG on Godot (Windows + Linux)
recreating the FFBE experience from lawful acquired data: original
pixel-art assets, original game rules where evidenced, explicit
remastered adaptations where the original was server-dependent, and
a CUSTOM namespace for future original content. No real-money
purchases, no mandatory account/server.

## Pillars

1. **Offline-first fidelity** — every system works without network;
   server-only behaviors replaced by documented local equivalents.
2. **Evidence honesty** — every mechanic labeled
   ORIGINAL_RULE / REMASTERED_ADAPTATION / CUSTOM_EXTENSION and
   VERIFIED / PARTIAL / UNVERIFIED / UNAVAILABLE (V2.04 registry).
3. **Historical preservation** — GL/JP regional identities kept
   separate; collab and event history browsable (EV01–EV10).
4. **Extensibility** — validated content packs, custom namespace,
   era/region rule profiles for the battle engine.
5. **Desktop-first UX** — keyboard/mouse + controller-ready,
   pixel-perfect scaling, no V1 usability regressions.

## Non-goals

- No online multiplayer, leaderboards, or IAP.
- No claim of complete original restoration — coverage is bounded
  by acquired sources (see TABLE_RECONCILIATION.md).
- No gameplay implementation in this milestone.

## System map

| System | Doc | Owner reqs |
|---|---|---|
| Core loop | CORE_GAMEPLAY_LOOP | — |
| Characters | CHARACTER_AND_PROGRESSION_DESIGN | SM04 partial |
| Battle | BATTLE_SYSTEM_DESIGN | — |
| Gacha | GACHA_SYSTEM_DESIGN | SM01–SM04 |
| Events | EVENT_CENTER_DESIGN | EV01–EV10 |
| Economy | OFFLINE_ECONOMY_DESIGN | SM03 |
| Story/World | STORY_AND_WORLD_DESIGN | EV05–EV07 |
| Endgame | ENDGAME_DESIGN | — |
| UI/UX | UI_UX_DESIGN | — |
| Asset viewer | ASSET_VIEWER_SPECIFICATION | V2.08 gate |
| Save | SAVE_SYSTEM_DESIGN | SM03/SM04 |
| Content/data | CONTENT_REQUIREMENTS | EV10 |
| Storage | STORAGE_LIFECYCLE_PLAN | — |
| Roadmap | IMPLEMENTATION_DEPENDENCIES | — |
| Traceability | REQUIREMENTS_TRACEABILITY | all |
| Decisions | OWNER_DECISIONS_REQUIRED | — |

## Decision policy

OWNER_CONFIRMED = exact owner text (SM01–04, EV01–10, platforms,
offline, pixel-art, no-IAP). PROPOSED = this GDD's recommendation.
RESEARCH_REQUIRED = blocked on V2.06–V2.08 evidence.
BLOCKED = needs owner input or unavailable data.

---

## Platform requirement (owner-mandated, V2.08)

FFBE Remastered targets **native Windows and Linux desktop**. All UI is PC-first landscape 16:9 (1920×1080 reference, minimum 1280×720), keyboard+mouse with controller-ready navigation, windowed/fullscreen, pixel-perfect nearest-neighbor sprites. Portrait/mobile layouts are out of scope (UI-PL01..UI-PL07).

---

## Visual identity & V2 foundation (V2.09)

- **Crimson Eclipse** is the official UI theme (owner-selected palette: `#160F13`/`#291A21`/`#572735`/`#CD8E6C`/`#F4E5DF`), implemented as a reusable Godot Theme in `game/v2/ui/crimson_theme.gd`.
- V2 architecture: `game/v2/` — `core/` services (diagnostics, settings, save repository, authorization, content repository, session, audio, app router) + `screens/` + `data/synthetic_pack/` (project-owned demo content). V1 remains archived under `game/scenes/` etc.; default launch opens V2.
- Immutable pack content is separated from mutable player session state; rights fail closed via `data/canonical/authorizations.json`.
