# Character & Progression Design

Evidence: V2.04 CHARACTER_PROGRESSION + TABLE_RECONCILIATION.
Confirmed tables: F_UNIT_MST (29,128 records cross-provider),
F_UNIT_GROW_MST, F_UNIT_EXP_PATTERN_MST, F_UNIT_CLASS_UP_MST,
F_UNIT_SERIES_* (challenge/hidden-skill/lv-acquire/nv-piece/
power-up-point), F_UNIT_EX_BONUS_MST, F_HIDDEN_SKILL_MST,
F_LIMITED_SKILL_MST, F_VISION_CARD_* (MST+GROW+EXP_PATTERN+
LV_ACQUIRE+ABILITY_*), F_MATERIA_MST/LIMIT_MST, F_BEAST_* (20
beasts — esper-equivalent), F_LEADER_SKILL_MST, F_ABILITY_MST.
Absent-from-sources: F_TMR_*/F_STMR_*/F_ESPERS_*/F_LATENT_MST/
F_AWAKENING_MST/F_NEO_VISION_MST/F_BRAVE_SHIFT_MST/F_TRANCE_MST —
coverage depends on aEnigmatic datasets (unit_latent_skills,
unit_brave_shift) and V2.07 decode.

## Design

- **Collection/encyclopedia:** every owned unit + forms; filters by
  region (GL/JP/CUSTOM), element, role, rarity. Missing assets
  flagged, never fabricated.
- **Stats:** HP/MP/ATK/DEF/MAG/SPR; final=(base×growth+equip)×
  (1+passive%+buff%) — PROPOSED order per MEC-STAT-01 (PARTIAL).
- **Leveling:** EXP_PATTERN tables; cap+cap-break via items/quests.
- **Awakening/NV/EX:** distinct paths where data exists
  (F_UNIT_SERIES_NV_PIECE_MST evidences NV pieces); exact step
  costs RESEARCH_REQUIRED.
- **Brave Shift/SLB/Trance:** Brave Shift dataset exists
  (aEnigmatic unit_brave_shift); mechanics PARTIAL → V2.07.
- **Leader skills:** F_LEADER_SKILL_MST (797); category-scoped auras.
- **Trust/TMR/STMR:** tables absent → REMASTERED_ADAPTATION design
  needed or mark unavailable; owner decision (OWNER_DECISIONS #4).
- **Duplicates:** shard/convert flow REMASTERED_ADAPTATION pending
  original-rule evidence.
- **Ability enhancement:** F_ABILITY_MST + panels; enhancement via
  items (F_RECIPE_MST 4,466).
- **Latent abilities:** aEnigmatic unit_latent_skills dataset —
  grid/socket model PARTIAL.
- **Equipment:** F_EQUIP_ITEM_MST 25,860; restrictions per unit;
  True Doublehand/Dual Wield rules PARTIAL.
- **Materia:** F_MATERIA_MST 5,091 + LIMIT_MST; socket grants.
- **Vision Cards:** full MST family (1,034 base) — collection,
  growth, exp patterns, ability conditions.
- **Espers:** F_BEAST_* (20 entities) is the evidenced
  companion/esper system; "esper boards" UNVERIFIED → treat beast
  system as canonical, esper naming CUSTOM_ADAPTATION.

## Acceptance criteria

- Unit detail shows all evidenced stats/skills/forms with source
  badges; CUSTOM units visually distinct.
- Every progression action writes ledger entry (SM04).
- No progression math hardcoded outside rule-profile config.
