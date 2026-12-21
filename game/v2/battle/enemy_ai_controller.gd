class_name V2EnemyAIController
extends RefCounted
## Battle-scoped memory. Only the engine dispatches the chosen command.
var profiles := {}
var diagnostics := false
var print_traces := "--ai-trace" in OS.get_cmdline_user_args()
var traces := []


func register(uid: int, data: Dictionary) -> bool:
	var profile := V2EnemyAIProfile.new()
	if not profile.configure(data):
		return false
	profiles[uid] = profile
	return true


func decide(engine: V2BattleEngine, actor: V2BattleUnit, blocked := "") -> Dictionary:
	var p: V2EnemyAIProfile = profiles[actor.uid]
	var state := engine.state
	var start := Time.get_ticks_usec() if diagnostics else 0
	var decision := {"selected":{}, "targets":[], "reason":blocked, "phase":p.phase + 1}
	var candidates := []
	if not actor.can_act():
		decision.reason = "dead or already acted"
	if decision.reason == "":
		p.update_phase(actor)
		decision.phase = p.phase + 1
		var commands := [{"type":"attack","actor_uid":actor.uid}]
		for ab in actor.abilities:
			commands.append({"type":"ability","actor_uid":actor.uid,"ability_id":ab.id})
		var best := -1
		for cmd in commands:
			for option in V2EnemyActionEvaluator.candidates(engine, actor, p, cmd):
				candidates.append(option)
				# Stable loadout order then roster UID order. No RNG draws.
				if int(option.get("score", -1)) > best:
					best = option.score
					decision.selected = option.command
					decision.targets = option.targets
		if decision.selected.is_empty():
			decision.reason = "no legal useful target"
	if diagnostics:
		decision.merge({"seed":state.rng.seed, "turn":state.turn_number, "actor":actor.uid,
			"profile":p.name, "hp":actor.hp, "mp":actor.mp, "candidates":candidates,
			"tie":"loadout then roster, no draws", "validation":"skipped", "execution":"skipped",
			"usec":Time.get_ticks_usec() - start})
		traces.append(decision)
	return decision

func log_decision(decision: Dictionary) -> void:
	if diagnostics and print_traces:
		print("AI ", JSON.stringify(decision))
