# Canonical Schema

Machine-readable: `data/canonical/schemas/entities.json`
(schema_version `canonical-entities/v1`, **97 entity types**).

## Conventions

- Every entity has `id` (canonical identity string) + `provenance`
  where source-derived.
- Field spec: `{type, req, desc, values?}`. Types: str/int/num/
  bool/id/idlist/enum/obj/any.
- `{"$unresolved": "reason"}` is a legal value for ANY field —
  explicit unknown, never guessed.
- Unknown fields in records are preserved and reported by
  `schemas.unknown_fields()` — never silently dropped.
- Missing values stay absent or `$unresolved`; never zero/ fabricated.

## Coverage vs GDD

| GDD group | Entities |
|---|---|
| Character | unit, unitform, unitstats, growthcurve, awakening, exawakening, braveshift, trustreward, unitfragment, leaderskill, unitcategory |
| Combat | ability, magic, passive, limitburst, superlimitburst, effect, effectgroup, chainfamily, hittiming, targetingrule, battleruleprofile, enemy, enemypart, enemyskill, aicondition, aiaction, encounter, battlewave |
| Equip/progression | weapon, armor, accessory, materia, item, equipmentrestriction, recipe, visioncard, esper, esperboard, abilityenhancement, latentability |
| World | storyseason, storychapter, scenario, dialogue, world, town, area, maproute, dungeon, mission, questobjective, reward, droptable |
| Economy | currency, currencymount, shop, exchangeoffer, customerlimit, rewardpolicy |
| Gacha | banner, summonpool, ratetable, summonoffer, stepuprule, guaranteerule, pitypolicy, unitselector, bannerfamily |
| Events | eventdefinition, eventoccurrence, historicalschedule, availabilitypolicy, eventstage, eventmission, eventreward, eventcurrency, eventexchange, raiddefinition, raidsummonpool, collaborationseries, collaborationpack |
| Endgame | trialdefinition, arenadefinition, darkvisionsdefinition, clashofwillsdefinition, scoringrule, moderewardpolicy |
| Assets | assetreference, spritesheet, spriteframe, animationsequence, illustration, icon, battlebackground, audioreference, containermemberreference |

## Gacha contract highlights (SM01–SM04)

- `banner.tags` is a LIST — standard/limited/step_up/collab are
  non-exclusive attributes.
- `rate_provenance` mandatory; `rates` absent = unknown (never 0).
- `ratetable.provenance` must state authored-vs-original.
- `pitypolicy.provenance` defaults remastered_authored.

## Event contract highlights (EV01–EV10)

- `eventdefinition` (immutable) vs `eventoccurrence` (historical
  schedule/rerun) vs player state (save contracts) — separated.
- `historicalschedule` provenance required; unevidenced dates null.
- `collaborationpack.rights_state` per-series.
