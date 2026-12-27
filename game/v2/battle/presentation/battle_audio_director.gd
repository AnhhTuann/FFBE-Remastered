class_name V2BattleAudioDirector
extends RefCounted
## Battle audio presentation controller (V2.12D).
##
## Maps typed battle events to semantic sound cues played through
## V2AudioManager (V2.audio autoload). All cues are real decoded FFBE
## assets from the local audio catalog — provenance/confidence is
## recorded per binding in docs/v2/V2.12D_AUDIO_COVERAGE.md.
##
## Timing policy (documented, honest):
##   - BGM: battle theme on battle_start, victory/defeat stingers.
##   - SFX: action-level bindings only. Per-frame animation sync is
##     UNVERIFIED upstream (MST/CGS carry no per-frame audio events),
##     so whooshes fire at action_start and impacts at each hit event
##     (multi-hit actions produce one impact per hit, matching the
##     engine's hit_sequence events).
##   - Dedup: identical cue cannot retrigger within DEDUP_MS.

const DEDUP_MS := 90

# semantic cue map — cue_name is a catalog cue (may contain "; "
# alternates; V2AudioManager picks the first resolvable asset).
const CUES := {
	"bgm_battle": "bgm_rsaga_Battle1",
	"bgm_victory": "bgm_imperial_saga_btl_win",
	"jingle_gameover": "se_battle_gameover",
	"ui_decide": "se_battle_decide_1",
	"swing_phys": "se_attack_sword_slash_1",
	"swing_fight": "se_attack_fight_punch_1",
	"impact_phys": "se_ev_impact_normal",
	"impact_crit": "se_battle_critical",
	"impact_magic": "se_magic_impact_1",
	"heal": "se_magic_heal_1",
	"buff": "se_special_status_up_1",
	"debuff": "se_special_status_down_1",
	"cure": "se_magic_dia_1",
	"unit_down": "se_battle_extinct_1",
	"lb_open": "se_battle_limitopen_1",
	"lb_max": "se_battle_limitmax_1",
	"chain": "se_battle_chain_normal",
	"chain_element": "se_battle_chain_element",
	"block": "se_ev_common_whiteout_short",
	"poison_tick": "se_special_poison_1",
	"escape": "se_battle_escape_1",
}

# status ailment -> dedicated SE where one exists in the catalog
const STATUS_CUES := {
	"poison": "se_special_poison_1",
	"blind": "se_special_blind_1",
	"sleep": "se_special_sleep_1",
	"paralysis": "se_special_paralysis_1",
	"confusion": "se_special_confusion_1",
	"petrification": "se_special_mineralization_1",
	"silence": "se_special_silence_1",
	"charm": "se_special_charm_1",
	"disease": "se_special_disease_1",
	"darkness": "se_special_darkness_1",
	# stop / doom: no dedicated SE found in catalog — debuff fallback,
	# recorded as a missing dedicated binding (see coverage doc)
}

# element index -> magic cast SE (Ver36_SE decoded names)
const ELEMENT_CUES := {
	0: "se_magic_fire_1",          # fire
	1: "se_magic_blizzard_1",      # ice
	2: "se_magic_thunder_1",       # lightning
	3: "se_magic_water_1",         # water
	4: "se_magic_earthquake_1",    # earth
	5: "se_magic_aero_1",          # wind
	6: "se_magic_holy_1",          # light
	7: "se_magic_dark_1",          # dark
}

# element index -> physical elemental slash SE (attack whoosh)
const ELEMENT_SLASH_CUES := {
	0: "se_attack_fire_slash_1",
	1: "se_attack_ice_slash_1",
	2: "se_attack_thunder_slash_1",
	3: "se_attack_water_slash_1",
	4: "se_attack_quake_slash_1",
	5: "se_attack_aero_slash_1",
	6: "se_attack_holy_slash_1",
	7: "se_attack_dark_slash_1",
}

const ELEMENT_NAMES := ["fire", "ice", "lightning", "water",
	"earth", "wind", "light", "dark"]

var _generation := 0
var _battle_streams := {}
var _last_played := {}           # cue_name -> msec
var _missing := {}               # cue_name -> reason (dedup'd)
var _lb_opened := false
var stats := {"played": 0, "missing": 0, "deduped": 0}

## V2.12D.2: uid -> unitform native id resolver, installed by the
## presenter. Used to look up VERIFIED_SOURCE limitburst_sound
## bindings (F_LIMITBURST_MST id == unitform id space).
var native_resolver := Callable()
var _lb_cue_cache := {}          # native -> Array of cue names


func _audio():
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("/root/V2")
	return null


func _now_ms() -> int:
	return Time.get_ticks_msec()


func _play(cue_key: String, opts := {}) -> void:
	_play_named(CUES.get(cue_key, cue_key), opts)


var playback_trace: Array[Dictionary] = []
var _event := ""
var _event_ms := 0
var _stamp := {}
var _last_sequence := -1


func _trace(cue: String, result: String, player: AudioStreamPlayer = null) -> void:
	var record := {"event": _event, "event_ms": _event_ms, "cue": cue,
		"dispatch_ms": _now_ms(), "result": result}
	record.merge(_stamp)
	if player:
		var bus := AudioServer.get_bus_index(player.bus)
		record.merge({"player": player.get_instance_id(), "bus": player.bus,
			"active": player.playing, "duration_s": player.stream.get_length(),
			"volume_db": player.volume_db, "muted": bus < 0 or AudioServer.is_bus_mute(bus),
			"bus_db": AudioServer.get_bus_volume_db(bus) if bus >= 0 else -INF})
	if playback_trace.size() >= 256:
		playback_trace.pop_front()
	playback_trace.append(record)


func _play_named(cue_name: String, opts := {}) -> void:
	var now := _now_ms()
	# Deaths are already unique per transition. Simultaneous kills
	# must each start a player even inside the normal cue cooldown.
	if _stamp.is_empty() and cue_name != CUES.unit_down and now - int(_last_played.get(cue_name, -100000)) < DEDUP_MS:
		_trace(cue_name, "deduped")
		stats["deduped"] = int(stats["deduped"]) + 1
		return
	var v2 = _audio()
	if v2 == null or v2.audio == null:
		_record_missing(cue_name, "audio service unavailable")
		return
	var player = v2.audio.play_cue(cue_name, opts)
	if player == null:
		_record_missing(cue_name, "no decoded asset")
		return
	_battle_streams[player] = player.stream
	_trace(cue_name, "started", player)
	_last_played[cue_name] = now
	stats["played"] = int(stats["played"]) + 1


func _record_missing(cue: String, reason: String) -> void:
	_trace(cue, reason)
	if not _missing.has(cue):
		_missing[cue] = reason
		stats["missing"] = int(stats["missing"]) + 1


func missing_report() -> Dictionary:
	return _missing.duplicate()


# ------------------------------------------------------------------
# Event mapping — keys are V2BattleState EV_* type strings
# ------------------------------------------------------------------

func handle_event(ev: Dictionary) -> void:
	if ev.has("tick"):
		# Simultaneous impacts have distinct event identities. Suppress only
		# a repeated dispatch, never a second actor playing the same cue.
		if int(ev.seq) <= _last_sequence:
			return
		_last_sequence = ev.seq
		_stamp = {"seq":ev.seq, "tick":ev.tick, "action_id":ev.action_id,
			"hit_index":ev.get("hit_index",-1)}
	_event = str(ev.get("type", ""))
	_event_ms = _now_ms()
	var v2 = _audio()
	if v2 == null or v2.audio == null:
		_stamp = {}
		return
	var t := _event
	var d: Dictionary = ev.get("data", {})
	match t:
		"battle_start":
			v2.audio.play_bgm(CUES["bgm_battle"])
		"victory":
			v2.audio.play_bgm(CUES["bgm_victory"])
		"defeat":
			v2.audio.stop_bgm()
			_play("jingle_gameover")
		# status_death is informational only — the accompanying
		# unit_defeat event owns the single defeat cue, so a doom
		# kill never plays unit_down twice.
		"unit_defeat":
			_play("unit_down")
		"special_launch":
			_play("swing_phys" if d.pose == "limit" else "swing_fight")
		"action_start":
			if d.has("special"):
				_play("lb_open")
			else:
				_on_action_start(d)
		"hit":
			_on_hit(d)
		"heal":
			_play("heal")
		"mp_regen", "regeneration":
			_play("heal")
		"buff":
			_play("debuff" if _is_debuff_event(d) else "buff")
		"modifier_applied":
			_play("buff" if str(d.get("type", "")) != "barrier"
				else "block")
		"status_applied":
			_on_status(d)
		"status_cured", "effect_removed", "effect_expired", \
		"effect_dispelled", "modifier_cleared":
			_play("cure")
		"status_resisted", "effect_resisted":
			_play("debuff")
		"status_refreshed":
			pass   # duration refresh only — no dedicated SE verified
		"status_damage":
			_play("poison_tick")
		"barrier_absorb":
			_play("block")
		"gauge_change":
			if d.get("source") not in ["impact","special"]:
				_on_gauge(d)
		"chain":
			_play("chain_element"
				if int(d.get("element", -1)) >= 0 else "chain")
		_:
			pass

	_stamp = {}


func _is_debuff_event(d: Dictionary) -> bool:
	if d.get("debuff", false):
		return true
	if str(d.get("kind", "")) == "debuff":
		return true
	return float(d.get("pct", 0)) < 0


func _on_action_start(d: Dictionary) -> void:
	var family := str(d.get("family", "physical"))
	var element := int(d.get("element", -1))
	var kind := str(d.get("kind", "attack"))
	var aname := str(d.get("ability_name", "")).to_lower()
	if family == "magic":
		if element >= 0 and element < ELEMENT_CUES.size():
			_play_named(ELEMENT_CUES[element])
		else:
			_play_named("se_magic_burst_1")
	elif kind == "ability" and "limit" in aname:
		# Limit Burst: play the unit's VERIFIED_SOURCE LB SE chain
		# (F_LIMITBURST_MST -> effect group -> SE, action-level
		# timing — see V2.12D_AUDIO_COVERAGE). Units without a
		# verified binding fall back to the generic open cue.
		if not _play_limit_sounds(d):
			_play("lb_open")
	elif element >= 0 and element < ELEMENT_SLASH_CUES.size():
		_play_named(ELEMENT_SLASH_CUES[element])
	elif "kick" in aname or "punch" in aname:
		_play("swing_fight")
	else:
		_play("swing_phys")


func _on_hit(d: Dictionary) -> void:
	var family := str(d.get("family", "physical"))
	if family == "magic":
		_play("impact_magic")
	else:
		_play("impact_phys")


func _on_status(d: Dictionary) -> void:
	var status := str(d.get("status", "")).to_lower()
	var cue: String = STATUS_CUES.get(status, "")
	if cue != "":
		_play_named(cue)
	else:
		_play("debuff")
		_record_missing("se_special_%s" % status,
			"no dedicated status SE in catalog")


## Verified per-unit Limit Burst SEs. Returns true when at least
## one binding resolved. Multiple SEs on one LB record are staggered
## ~0.4 s (action-level approximation — true sequencing is not in
## the MST tables).
func _play_limit_sounds(d: Dictionary) -> bool:
	if not native_resolver.is_valid():
		return false
	var native := str(native_resolver.call(int(d.get("actor", -1))))
	if native == "":
		return false
	if not _lb_cue_cache.has(native):
		var cues: Array = []
		var v2 = _audio()
		if v2 != null and v2.audio != null:
			v2.audio.load_catalog()
			for b in v2.audio.bindings("limitburst_sound"):
				if str(b.get("ref_id", "")) != native:
					continue
				if str(b.get("confidence", "")) != "VERIFIED_SOURCE":
					continue
				var t := str(b.get("target", ""))
				if t.begins_with("cue:"):
					var cue := t.trim_prefix("cue:")
					if not cues.has(cue):
						cues.append(cue)
		_lb_cue_cache[native] = cues
	var cues: Array = _lb_cue_cache[native]
	if cues.is_empty():
		return false
	var tree := Engine.get_main_loop() as SceneTree
	for i in range(cues.size()):
		var cue: String = cues[i]
		if i == 0:
			_play_named(cue)
		elif tree:
			tree.create_timer(0.4 * i).timeout.connect(
				_delayed_cue.bind(cue, _generation))
	return true


func _on_gauge(d: Dictionary) -> void:
	if str(d.get("gauge", "")) != "lb":
		return
	var amount := int(d.get("amount", 0))
	var total := int(d.get("total", -1))
	if amount <= 0:
		return
	if (total >= 100 or total < 0) and not _lb_opened:
		_lb_opened = true
		_play("lb_max")
	else:
		_play("lb_open")


## UI interaction sounds (command menu, target confirm/cancel).
func ui_decide() -> void:
	_play("ui_decide")


func ui_cancel() -> void:
	# no dedicated battle-cancel SE verified in catalog; reuse decide
	# rather than inventing a binding (documented in coverage report)
	_play("ui_decide")


func _delayed_cue(cue: String, generation: int) -> void:
	if generation == _generation:
		_play_named(cue)


func reset_battle() -> void:
	_generation += 1
	_last_sequence = -1
	_stamp = {}
	# The shared pool may already have reassigned a channel.
	for player in _battle_streams:
		if is_instance_valid(player) and player.stream == _battle_streams[player]:
			player.stop()
	_battle_streams.clear()
	stats = {"played":0, "missing":0, "deduped":0}
	_missing.clear()
	_event = ""
	_event_ms = 0
	_lb_opened = false
	_last_played.clear()
	playback_trace.clear()
