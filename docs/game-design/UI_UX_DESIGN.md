# UI/UX Design

## V1 review findings (to avoid)

- Exposed technical identifiers, text clipping, oversized headers,
  empty layouts, low information density on detail screens.
- V1 scenes exist under Godot project — reusable patterns:
  panel/frame styling, pixel font approach, screen-transition
  flow. (Inventory: `game/` scenes reviewed; final reuse decided
  in V2.09+.)

## Screen inventory (PROPOSED)

Home dashboard · Story/World map · Party builder · Unit detail ·
Equipment · Progression panels · Summon center · Event Center ·
Battle HUD · Battle results · Inventory · Shops/exchange ·
Endgame hub · Settings · Save management · Asset viewer.

## Navigation

- Desktop-first: mouse + full keyboard; controller-ready nav
  graph (focus chains defined per screen).
- Consistent layout grid; min window 1280×720, responsive scale;
  pixel-art UI scaled integer-factor where possible.
- Every entity screen shows: name, art, provenance badge
  (original GL/JP/community/custom), missing-content marker.

## Wireframes (low-fi)

```
HOME: [Continue] [Story] [Events] [Summon] [Units] [Endgame]
      [Quests] [Shops] [Archive] [Settings]   + party quick-bar
UNIT DETAIL: portrait | stats grid | skills list | gear slots |
             progression tabs | provenance footer
BATTLE HUD:  party frames (HP/MP/LB) | command menu | log ticker |
             chain indicator | target selector
EVENT CENTER: filter rail | card grid (art+dates+state) | detail
SUMMON:      banner carousel | rate panel | history | results
```

## Usability requirements

- No raw IDs on player-facing screens (names resolved via text
  tables; fallback "Unnamed #id" only in debug).
- Text overflow: auto-shrink/wrap, never clip.
- Empty states explain why (locked vs missing vs filtered).
- Confirm dialogs for irreversible spends (summon currency).
