# V2.04 — Chain System & Frame Timing

Registry: MEC-CHAIN-01. Verification: PARTIAL.

## 1. Data foundation (VERIFIED presence)

- `F_CHAIN_FAMILY_MST` — 30 chain families (fire/ice/water/wind/
  earth/light/darking + physical variants).
- `F_CHAIN_FAMILY_DETAIL_MST` — 13,787 rows linking abilities/effects
  to chain family + parameters.
- `F_TEXT_CHAIN_FAMILY_NAME` — 30 localized names.
- `F_ABILITY_MST` rows carry chain-related fields (obfuscated tokens).

## 2. Chain mechanics (community-documented)

- **Hit frames / cast frames:** each attack has startup (cast) frames
  then hit frames; chain window opens at hit frame. Visual animation
  frames ≠ gameplay hit timing — must separate (per milestone).
- **Chain families:** attacks tagged to family continue the chain if
  they land within the window; chain level rises per linked hit.
- **Types:** normal chains (any attack), elemental chains (same
  element), spark chains (light+dark).
- **Interruption:** delay/buff/debuff or missing window breaks chain.
- **Multiplier:** chain damage bonus base cap is 4.0; cap
  increases exist via gear/abilities (era-dependent, UNVERIFIED values) —
  4.0 is NOT a universal immutable cap.
- **Multi-element:** hybrid attacks may chain multiple families —
  PARTIAL.
- **Multicast/dual-wield:** each hit can independently chain — PARTIAL.
- **Finishers:** chain-capstone abilities consume/extend chain —
  PARTIAL.
- **Simultaneous actions:** same-tick resolution order UNVERIFIED.

## 3. Frame metadata sources

- Elvlin `native-mst` + `static-cpk_extract` images: ability animation
  frames exist as assets; per-ability hit/cast frame numbers live in
  `F_ABILITY_MST` fields (obfuscated) — UNVERIFIED mapping.
- DaddyRaegen `unit_animated_csv`/`monster_animated_csv` (67k CSVs):
  animation metadata; CGG frame-table source-rect offset unresolved
  for 154 files → **V2.08**.
- Exvius `audit_summon_frames.py` exists → frame auditing was a known
  problem area.

## 4. Representative timeline (PARTIAL, for V2.08+)

```
t0: cast frames (ability startup animation)
t1: hit frame 1 -> chain window opens (family F, level 1)
t2: hit frame 2 within window -> level 2 ...
t3: window expires -> chain closes, multiplier applied at cap
```

Expected multiplier example (community): 3-chain at cap 4.0 adds
×4.0 damage bonus slot — exact accumulation curve UNVERIFIED.

## 5. Explicit non-goals

- V1 hardcoded chain cap MUST NOT be reused.
- CGG binary format decode → V2.08.
- Per-ability frame tables need token mapping → V2.07.
