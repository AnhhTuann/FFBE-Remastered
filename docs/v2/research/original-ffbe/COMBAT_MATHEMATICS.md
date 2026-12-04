# V2.04 — Combat Mathematics

Registry: MEC-STAT-01, MEC-DMG-01/02/03. Verification: **PARTIAL**
(community formula + shipped tables; chưa cross-check numeric).

## 1. Unit statistics (MEC-STAT-01)

6 stats: HP, MP, ATK, DEF, MAG, SPR. Nguồn: `F_UNIT_MST` + growth
(`F_UNIT_GROW_MST` chưa wired trong Exvius) + equipment + passives +
leader skills + active buffs. Pattern derived-not-stored confirmed.

- Stat caps & cap increases: era-dependent, UNVERIFIED per-era table.
- Pots/doors (ability-enhancing consumables): items datasets có
  entries; effect semantics PARTIAL.
- True Doublehand / True Dual Wield: alter effective ATK & weapon
  variance — rules documented community-side, PARTIAL.
- Weapon types: affect variance & attack typing; weapon imperils
  exist (MEC-DMG-03).
- Killer bonuses: race/type/weapon; multi-race enemies divide
  potency by race count; passive cap 4 (base 100% + 300%).
- LB/jump/evoke damage bonuses: separate multiplier slots
  (MEC-DMG-03); evoke & jump formulas UNVERIFIED (distinct paths).

## 2. Damage calculation (MEC-DMG-01/02/03)

### Physical (community-documented, exvius.fandom.com/wiki/Mechanics)

```
DMG = ATK² / DEF_eff × Modifier × LevelCorrection × WeaponVariance
      × FinalVariance × WeaponATKCorrection × Multipliers
```

- `DEF_eff = BaseDEF × (100 − (Break − Buff))/100 × (100 − IgnoreDEF)/100`
- Modifier = skill modifier (normal attack = 1)
- FinalVariance: uniform 0.85–1.00 step 0.01, mean ≈ 0.925
- WeaponVariance: per weapon-type table (UNVERIFIED values)
- WeaponATKCorrection: only older battles (era gate)
- Magical: MAG² / SPR_eff, same chain. Hybrid: PARTIAL.

### Multipliers (product, order documented; rounding UNVERIFIED)

chain bonus (base cap 4; cap increases exist — NOT immutable) × killers × jump boost (base cap 9) × elemental
res/weak × general/phys/mag mitigation × LB boost × weapon weakness
(÷ weapon count) × element boost.

- Crit: ×1.5 on normal attacks/certain skills; base 10%, cap 70%.
- Self-attack (party hits own): damage ÷ 10.
- Arena: damage cap 999 per cast before chain bonus.

### Worked example (PARTIAL — for future test spec)

ATK=500, DEF_eff=200, Modifier=2.0, FinalVariance=0.925,
WeaponVariance=1.0, LevelCorrection=1.0, WeaponATKCorrection=1.0,
Multipliers=1.0 → DMG = (500²/200)×2×0.925 = 2312.5 → rounding rule
UNVERIFIED (floor vs round per step).

## 3. Explicitly UNVERIFIED

- Level correction table values.
- Weapon variance per type.
- Hybrid damage stat weighting.
- Evoke/jump damage dedicated formulas.
- Rounding order (per-step floor vs final).
- Fixed damage formula.
- Healing formula (MAG-based, UNVERIFIED constants).

→ Không invent constants; test specs đánh dấu pending.
