class_name V2ScheduledAction
extends RefCounted
## One command in one round. No view, timer or engine references.

var action_id: int
var actor_uid: int
var command_type: String
var ability_id: String
var target_uids: Array
var priority: int
var scheduled_tick: int
var start_tick := -1
var commit_tick := -1
var hit_ticks := []
var recovery_tick := -1
var completion_tick := -1
var processed := []
var special := {}
var committed := false
var execution_state := "QUEUED"
var reason := ""
var terminal := false
var op: Dictionary
var timing: Dictionary
var cost: int
var label: String
var element: int
var family: String
var rolls := {} # per recipient, initialized at first impact
var decision := {}


func _init(id: int, tick: int, actor: V2BattleUnit, plan: Dictionary,
		targets: Array, profile: Dictionary, rank: int) -> void:
	action_id = id # monotonic enqueue sequence, including cancelled actions
	scheduled_tick = tick
	actor_uid = actor.uid
	ability_id = plan.get("ability_id", "")
	command_type = "attack" if ability_id.is_empty() else "ability"
	label = plan.name
	priority = rank
	cost = plan.get("mp_cost", 0)
	op = plan.ops[0].duplicate(true)
	timing = profile
	target_uids = targets.map(func(u): return u.uid)
	element = actor.element
	family = "magic" if op.op == "power_mag" else "physical"


func assign_ticks(start: int) -> void:
	start_tick = start
	commit_tick = start + timing.commit
	for offset in timing.offsets:
		hit_ticks.append(start + offset)
	recovery_tick = hit_ticks[-1] + timing.recovery
	completion_tick = recovery_tick + timing.finish


func summary() -> Dictionary:
	var row := {"id":action_id, "actor":actor_uid, "kind":command_type, "ability_id":ability_id,
		"label":label, "targets":target_uids.duplicate(), "priority":priority,
		"queued":scheduled_tick, "start":start_tick, "commit":commit_tick,
		"hits":hit_ticks.duplicate(), "processed":processed.duplicate(),
		"recovery":recovery_tick, "completion":completion_tick, "cost":cost,
		"committed":committed, "state":execution_state, "reason":reason,
		"timing":timing.apply, "fallback":timing.fallback}
	if special:
		row.special = special.duplicate(true)
	return row
