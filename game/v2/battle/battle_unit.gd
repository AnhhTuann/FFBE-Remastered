class_name V2BattleUnit
extends RefCounted
## Battle-local unit state (V2.12B).
##
## Holds a stat snapshot plus turn/battle-local modifiers. Never
## mutated outside the battle simulation; presentation layers read
## copies via to_dict().

const SIDE_ALLY := "ally"
const SIDE_ENEMY := "enemy"
const STATS := ["hp", "mp", "atk", "def", "mag", "spr"]

var uid := 0                    # battle-scoped unique id
var unit_id := ""               # canonical unit:/enemy: id
var form_id := ""               # canonical unitform:/enemyform id
var side := SIDE_ALLY
var display_name := ""
var level := 1
var element := -1               # attack element id, -1 = none/physical
var is_enemy := false

var hp_max := 1
var mp_max := 0
var base_stats := {}            # hp/mp/atk/def/mag/spr base values
var hp := 1
var mp := 0
## alive->dead transition latch for one-shot defeat events.
## Cleared automatically when the unit is revived (alive set back
## to true), so a later legitimate death notifies again.
var defeat_reported := false
var alive: bool = true:
	set(value):
		if value == alive:
			return
		if value:
			defeat_reported = false
		alive = value

# battle-local stat buffs: {stat: {"pct": float, "flat": int, "turns": int}}
var buffs := {}
# raw element_resist array from unitform (8 entries) — enemies may
# leave empty (physical-only defense profile)
var element_resist: Array = []
# turn-local flags
var acted_this_turn := false
var lb_gauge := 0
var lb_max := 100
var lb_gain := -1 # negative selects legacy credit
var escape_chance_bonus := 0.0
var abilities: Array = []       # [{id, desc, plan}] validated loadout
var attack_seq := {}            # normalized hit sequence
var ai := "attack"              # legacy attack/cycle or profile name
var element_name := ""

# V2.12C: Active effects system
var active_effects: Array = []  # Array of V2EffectInstance

# source metadata for logs/replay
var source_refs := {}
var provenance := {}


func _init() -> void:
	pass


func stat_base(stat: String) -> float:
	return float(base_stats.get(stat, 0))


## Effective stat after active percent/flat buffs. HP/MP return the
## *maximum* pool; current hp/mp are tracked separately.
func stat_eff(stat: String) -> float:
	var v := stat_base(stat)
	for b in buffs.get(stat, []):
		if int(b.get("turns", 0)) > 0:
			v *= 1.0 + float(b.get("pct", 0)) / 100.0
			v += float(b.get("flat", 0))
	return maxf(v, 0.0)


func buff_pct(stat: String) -> float:
	var total := 0.0
	for b in buffs.get(stat, []):
		if int(b.get("turns", 0)) > 0:
			total += float(b.get("pct", 0))
	return total


## Element resist % for element index, including temporary
## 'resist_<elem>' buffs. Positive = resist, negative = weak
## (community convention, PROVISIONAL).
func resist_pct(elem_idx: int) -> int:
	var base := 0
	if elem_idx >= 0 and elem_idx < element_resist.size():
		base = int(element_resist[elem_idx])
	var names := ["fire", "ice", "lightning", "water",
		"earth", "wind", "light", "dark"]
	if elem_idx >= 0 and elem_idx < names.size():
		base += int(buff_pct("resist_" + names[elem_idx]))
	base += int(buff_pct("resist_all"))
	return base


func apply_buff(stat: String, pct: float, turns: int,
		flat: int = 0) -> void:
	if not buffs.has(stat):
		buffs[stat] = []
	buffs[stat].append({"pct": pct, "flat": flat, "turns": turns})


func tick_buffs() -> void:
	for stat in buffs.keys():
		var keep := []
		for b in buffs[stat]:
			b["turns"] = int(b["turns"]) - 1
			if int(b["turns"]) > 0:
				keep.append(b)
		buffs[stat] = keep


func clear_buffs() -> void:
	buffs.clear()


func atk_eff() -> float:
	return stat_eff("atk")


func def_eff() -> float:
	return stat_eff("def")


func mag_eff() -> float:
	return stat_eff("mag")


func spr_eff() -> float:
	return stat_eff("spr")


## Returns actual HP restored (clamped to hp_max).
func heal(amount: int) -> int:
	if not alive:
		return 0
	var real := mini(amount, hp_max - hp)
	hp += real
	if hp >= hp_max:
		hp = hp_max
	return real


## Returns actual HP removed. Marks defeated at 0.
func damage(amount: int) -> int:
	if not alive:
		return 0
	var real := mini(amount, hp)
	hp -= real
	if hp <= 0:
		hp = 0
		alive = false
	return real


func restore_hp(amount: int) -> int:
	return heal(amount)


func spend_mp(amount: int) -> int:
	var real := mini(amount, mp)
	mp -= real
	return real


func gain_mp(amount: int) -> int:
	if not alive:
		return 0
	var real := mini(amount, mp_max - mp)
	mp += real
	return real


func gain_lb(amount: int) -> void:
	lb_gauge = clampi(lb_gauge + amount, 0, lb_max)


func can_act() -> bool:
	return alive and not acted_this_turn


func to_dict() -> Dictionary:
	var snapshot := {
		"uid": uid, "unit_id": unit_id, "form_id": form_id,
		"side": side, "name": display_name, "level": level,
		"element": element, "is_enemy": is_enemy,
		"hp": hp, "hp_max": hp_max, "mp": mp, "mp_max": mp_max,
		"stats": {
			"atk": atk_eff(), "def": def_eff(),
			"mag": mag_eff(), "spr": spr_eff(),
		},
		"element_resist": element_resist.duplicate(),
		"buffs": buffs.duplicate(true),
		"alive": alive, "lb_gauge": lb_gauge,
		"acted": acted_this_turn,
		"active_effects": active_effects.map(func(e): return e.to_dict()),
		"source_refs": source_refs.duplicate(),
	}
	if lb_gain >= 0:
		snapshot.merge({"lb_max":lb_max, "lb_gain":lb_gain})
	return snapshot
