# Implementation Dependencies (V2.06–V2.29)

## Vertical slice (early playable checkpoint)

Order: data loader → character viewer → animation preview →
party select → basic battle → reward settlement → save/load.

| Milestone | System | Depends on | Data needed | Assets | Acceptance tests | Blockers |
|---|---|---|---|---|---|---|
| V2.06 | Canonical schema | V2.04 registry, TABLE_RECONCILIATION | confirmed tables only | — | schema validation suite | none |
| V2.07 | Data normalization | V2.06 | Elvlin tokens, aEnigmatic fields | — | decode coverage report | obfuscated fields |
| V2.08 | Asset pipeline + viewer | V2.06 | asset manifests | sprites/CSV/CPK refs | ASSET_VIEWER_SPEC checklist | CGG/CPK decode |
| V2.09+ | Godot foundation | V2.08 | runtime packs | pixel assets | headless tests | — |
| slice | Character viewer | V2.08 | unit tables | unit sprites | viewer spec | — |
| slice | Basic battle | V2.06/07 | ability/effect/chain tables | battle BG | TS-DMG/CHAIN specs | PARTIAL formulas → PR-* rules |
| slice | Rewards+save | slice battle | ledger schema | — | idempotency tests | — |

## System → milestone map

- V2.06: canonical data architecture (confirmed tables).
- V2.07: normalization + token decode (unblocks most PARTIAL→
  VERIFIED upgrades).
- V2.08: asset conversion + Asset Viewer (owner visual gate).
- V2.09–V2.12: engine foundation, character/progression.
- V2.13–V2.16: battle system (formulas per rule profiles).
- V2.17–V2.19: gacha + economy.
- V2.20–V2.22: Event Center + story/world.
- V2.23–V2.25: endgame + UI polish.
- V2.26: economy/balance tuning.
- V2.27–V2.29: integration, QA, release prep.

## Owner approval gates

- V2.05 GDD approval (this doc set).
- Provisional rules PR-* adoption.
- Offline gacha rates/pity values.
- Economy numeric balance (V2.26).
- CUSTOM content first pack.
- Rights/redistribution gate (unchanged BLOCKED).
