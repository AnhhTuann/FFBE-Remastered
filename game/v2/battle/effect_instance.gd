class_name V2EffectInstance
extends RefCounted
## Single effect instance applied to a unit (V2.12C).
##
## Represents an active effect with lifecycle management:
## - Application time and duration
## - Stacking rules (replace, additive, strongest-wins)
## - Dispel eligibility
## - Status resistance checks
##
## All state changes produce traceable events for battle logs.

const LIFECYCLE_APPLIED := "applied"
const LIFECYCLE_ACTIVE := "active"
const LIFECYCLE_EXPIRED := "expired"
const LIFECYCLE_DISPELLED := "dispelled"
const LIFECYCLE_REMOVED := "removed"

# Effect types
const TYPE_BUFF := "buff"
const TYPE_DEBUFF := "debuff"
const TYPE_STATUS := "status"
const TYPE_ADVANCED := "advanced"
const TYPE_GAUGE := "gauge"

# Stacking rules
const STACK_REPLACE := "replace"        # new replaces old
const STACK_ADDITIVE := "additive"      # values add together
const STACK_STRONGEST := "strongest"    # strongest wins
const STACK_INDEPENDENT := "independent" # multiple instances allowed

var effect_id := ""                     # unique instance id
var opcode_key := ""                    # source opcode key
var semantics: Array = []               # effect semantics
var category := ""                      # V2EffectRegistry category
var confidence := ""                    # source confidence class
var type := TYPE_BUFF                   # effect type
var target_uid := -1                    # unit this effect is on
var caster_uid := -1                    # unit who applied this
var applied_turn := 0                   # turn when applied
var duration_turns := 0                 # duration in turns (0 = permanent)
var remaining_turns := 0                # turns remaining
var params := {}                        # effect parameters
var stacking_rule := STACK_REPLACE      # how this stacks
var dispellable := true                 # can be dispelled
var status_resistance := 0.0            # 0-100 resistance %
var proc_chance := 100.0                # % chance to apply on hit
var lifecycle_state := LIFECYCLE_APPLIED
var metadata := {}                      # additional effect data
var source_refs := {}                   # source data references


func _init() -> void:
	pass


## Initialize effect instance
func initialize(p_opcode_key: String, p_semantics: Array, 
		p_category: String, p_confidence: String, p_type: String,
		p_target_uid: int, p_caster_uid: int, p_params: Dictionary,
		p_duration: int, p_metadata: Dictionary = {}) -> void:
	effect_id = "%s_%d_%d" % [p_opcode_key.replace(",", "_"), 
		p_target_uid, Time.get_ticks_msec()]
	opcode_key = p_opcode_key
	semantics = p_semantics.duplicate()
	category = p_category
	confidence = p_confidence
	type = p_type
	target_uid = p_target_uid
	caster_uid = p_caster_uid
	applied_turn = 0  # set by engine
	duration_turns = p_duration
	remaining_turns = p_duration
	params = p_params.duplicate(true)
	metadata = p_metadata.duplicate(true)
	
	# Determine stacking rule based on category
	stacking_rule = _determine_stacking_rule()
	
	# Determine dispellable based on type
	dispellable = _is_dispellable()
	
	# Extract status resistance if applicable
	status_resistance = float(params.get("resistance", 0.0))
	proc_chance = float(params.get("proc_chance", 100.0))
	
	lifecycle_state = LIFECYCLE_APPLIED


## Determine stacking rule based on effect category and semantics
func _determine_stacking_rule() -> String:
	# Status ailments typically don't stack (replace)
	if type == TYPE_STATUS:
		return STACK_REPLACE
	
	# Buffs/debuffs may stack depending on semantics
	var sem_text := " ".join(semantics).to_lower()
	if "stack" in sem_text or "additive" in sem_text:
		return STACK_ADDITIVE
	if "strongest" in sem_text:
		return STACK_STRONGEST
	
	# Default: replace for most effects
	return STACK_REPLACE


## Check if effect can be dispelled
func _is_dispellable() -> bool:
	# Some effects are undispellable (e.g., certain passives)
	var sem_text := " ".join(semantics).to_lower()
	if "undispellable" in sem_text or "cannot dispel" in sem_text:
		return false
	return true


## Check if effect is active
func is_active() -> bool:
	return lifecycle_state == LIFECYCLE_ACTIVE and remaining_turns > 0


## Check if effect has expired
func is_expired() -> bool:
	return lifecycle_state == LIFECYCLE_EXPIRED or remaining_turns <= 0


## Activate effect (called when applied to unit)
func activate(current_turn: int) -> void:
	applied_turn = current_turn
	lifecycle_state = LIFECYCLE_ACTIVE
	if duration_turns > 0:
		remaining_turns = duration_turns


## Tick effect (called at end of turn)
func tick() -> bool:
	if duration_turns == 0:
		return true  # permanent effect
	remaining_turns -= 1
	if remaining_turns <= 0:
		expire()
		return false
	return true


## Expire effect
func expire() -> void:
	lifecycle_state = LIFECYCLE_EXPIRED
	remaining_turns = 0


## Dispel effect
func dispel() -> void:
	lifecycle_state = LIFECYCLE_DISPELLED
	remaining_turns = 0


## Remove effect (manual removal)
func remove() -> void:
	lifecycle_state = LIFECYCLE_REMOVED
	remaining_turns = 0


## Check if effect should proc (for status ailments)
func should_proc(rng: V2BattleRNG) -> bool:
	if proc_chance >= 100.0:
		return true
	if proc_chance <= 0.0:
		return false
	return rng.chance(proc_chance / 100.0)


## Get effect strength/value for stacking comparison
func get_strength() -> float:
	# Extract primary value from params
	for key in ["value", "amount", "pct", "power", "strength"]:
		if params.has(key):
			return float(params[key])
	return 0.0


## Check if this effect is stronger than another
func is_stronger_than(other: V2EffectInstance) -> bool:
	return get_strength() > other.get_strength()


## Serialize for battle log
func to_dict() -> Dictionary:
	return {
		"effect_id": effect_id,
		"opcode_key": opcode_key,
		"semantics": semantics.duplicate(),
		"category": category,
		"confidence": confidence,
		"type": type,
		"target_uid": target_uid,
		"caster_uid": caster_uid,
		"applied_turn": applied_turn,
		"duration_turns": duration_turns,
		"remaining_turns": remaining_turns,
		"params": params.duplicate(true),
		"stacking_rule": stacking_rule,
		"dispellable": dispellable,
		"status_resistance": status_resistance,
		"proc_chance": proc_chance,
		"lifecycle_state": lifecycle_state,
		"metadata": metadata.duplicate(true),
		"source_refs": source_refs.duplicate(true),
	}


## Create from dictionary (for deserialization)
static func from_dict(data: Dictionary) -> V2EffectInstance:
	var inst := V2EffectInstance.new()
	inst.effect_id = data.get("effect_id", "")
	inst.opcode_key = data.get("opcode_key", "")
	inst.semantics = data.get("semantics", [])
	inst.category = data.get("category", "")
	inst.confidence = data.get("confidence", "")
	inst.type = data.get("type", TYPE_BUFF)
	inst.target_uid = data.get("target_uid", -1)
	inst.caster_uid = data.get("caster_uid", -1)
	inst.applied_turn = data.get("applied_turn", 0)
	inst.duration_turns = data.get("duration_turns", 0)
	inst.remaining_turns = data.get("remaining_turns", 0)
	inst.params = data.get("params", {})
	inst.stacking_rule = data.get("stacking_rule", STACK_REPLACE)
	inst.dispellable = data.get("dispellable", true)
	inst.status_resistance = data.get("status_resistance", 0.0)
	inst.proc_chance = data.get("proc_chance", 100.0)
	inst.lifecycle_state = data.get("lifecycle_state", LIFECYCLE_APPLIED)
	inst.metadata = data.get("metadata", {})
	inst.source_refs = data.get("source_refs", {})
	return inst
