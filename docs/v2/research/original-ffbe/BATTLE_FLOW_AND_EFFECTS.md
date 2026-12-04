# V2.04 — Battle Flow & Combat Effects

Registry: MEC-EFF-01. Verification: PARTIAL.

## 1. Battle flow (community-documented + client evidence)

- Party: 5 units + 1 friend slot; unit categories (Attacker/Magic
  Attacker/Defender/Physical Hybrid/Magical Hybrid/Support) gate
  leader-skill/aura applicability.
- Turn structure: initiative from speed stat; turn start/end triggers
  exist (regen, buffs tick, doom etc.).
- Player action: Attack / ability / item / guard / swap (swap has
  cooldown); ability MP cost deducted.
- Enemy action: AiID-driven selection (see ENEMY_AI doc).
- Preemptive: first-strike flag on encounter/buffs.
- Normal attack: Modifier=1, weapon-based damage type, can crit.
- Guard: halves physical/magical damage (PARTIAL constant).
- Death: HP≤0 → death unless reraise/barrier; death removes from
  chain targeting.

## 2. Effect system (MEC-EFF-01)

Tables: `F_EFFECT_MST` (35,341 instances), `F_EFFECT_GROUP_MST`
(58,099), `F_ABILITY_MST` (185,084), `F_FIELD_EFFECT_MST` (1,633),
`F_HIDDEN_SKILL_MST` (273), `F_LIMITED_SKILL_MST` (319).

- Ability → effect_group → effect rows: stat mods (±%/flat), status
  ailments (poison/blind/silence/etc.), barriers (physical/magical/
  magical-barrier), dispel, reraise, regen, doom, gauge effects.
- Field effects: map-wide persistent modifiers (`F_FIELD_EFFECT_MST`
  + `F_TEXT_FIELD_EFFECT_*`).
- Morale effects: morale-battle abilities in season-event tables
  (`F_SEASON_EVENT_ABILITY_MST` 2,148).

## 3. Stacking / duration / precedence — PARTIAL

- Same-stat buffs: strongest-wins vs additive varies by effect type —
  per-effect rules UNVERIFIED without token mapping.
- Durations in turns; dispel removes buffs (not debuffs) typically —
  UNVERIFIED per effect.
- Reactions: counterattack, cover, provoke (force target), evasion,
  mirage (dodge), barrier absorb — presence in effect IDs confirmed;
  exact trigger order UNVERIFIED.

## 4. Taxonomy status

- **Supported (data-present):** stat buffs/debuffs, elemental
  res/weak/imperil, phys/mag res/imperil, barriers, dispel, reraise,
  regen, status ailments, gauge fill/drain, field effects.
- **Partially understood:** cover/provoke/counter/mirage trigger
  precedence, doom tick timing, barrier-vs-damage order.
- **Unknown:** exact token→behavior map for majority of effect IDs —
  assigned V2.07 normalization; unsupported codes must NOT be treated
  as no-ops (per milestone).

## 5. Victory/defeat/rewards

- Victory: all enemies dead → mission complete → rewards via native
  reward tuples (`exvius_rewards.py` grammar: kind:id:count:rate…
  3/4/5/7/9/10 fields).
- Defeat: retry from mission select; no permadeath.
- Battle rewards: first-clear vs repeat distinction (original:
  server-controlled; Exvius Lapis replay = adaptation).
