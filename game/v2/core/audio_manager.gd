class_name V2AudioManager
extends Node
## Shared game-facing audio service (V2.12A.4).
##
## Owns the audio bus layout, lazy stream loading, BGM intro/loop
## chaining, an SFX voice pool and persistent volume/mute settings.
## Gameplay code calls play_* APIs only — it never touches players,
## buses or files directly, so battle/story/gacha systems can integrate
## later without depending on playback details.
##
## Catalog: <FFBE_CACHE_ROOT>/audio/audio_catalog.json produced by
## tools/audio/build_catalog.py (local-only derived data). Streams are
## loaded lazily on first play; nothing is preloaded.

signal played(cue_id: String, bus: String)
signal stopped(cue_id: String, bus: String)
signal missing(cue_id: String, reason: String)

const CATALOG_REL := "audio/audio_catalog.json"
const BUS_NAMES := ["BGM", "SFX", "Voice", "Cinematic", "Ambient"]
const SETTING_KEYS := {
	"BGM": ["audio", "music"],
	"SFX": ["audio", "sfx"],
	"Voice": ["audio", "voice"],
	"Cinematic": ["audio", "cinematic"],
	"Ambient": ["audio", "ambient"],
}
const MAX_SFX_VOICES := 12
const MAX_VOICE_VOICES := 4

var settings: V2Settings = null
var diagnostics = null

var _catalog: Dictionary = {}
var _catalog_loaded := false
var _catalog_path := ""
var _streams := {}            # abs ogg path -> AudioStream
var _cue_assets := {}         # cue_name -> [asset dict]
var _acb_name_assets := {}    # acb stem -> [asset dict]
var _asset_by_id := {}        # asset_id -> asset dict
var _bgm_player: AudioStreamPlayer = null
var _bgm_asset := {}
var _bgm_queue: Array = []    # pending loop file after intro finishes
var _loop_players := {}       # player -> true when finished->replay armed
var _sfx_pool: Array[AudioStreamPlayer] = []
var _voice_pool: Array[AudioStreamPlayer] = []
var _one_shots := {}          # player -> cue_id (for stop tracking)
var _media_root := ""


func _init(s: V2Settings = null, diag = null) -> void:
	settings = s
	diagnostics = diag


func _ready() -> void:
	_ensure_buses()
	_ensure_players()
	_apply_volumes()


func _exit_tree() -> void:
	for p in _sfx_pool + _voice_pool + [_bgm_player]:
		if p:
			p.stop()
	_streams.clear()


# ---------------------------------------------------------------- buses

func _ensure_buses() -> void:
	for bus_name in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _apply_volumes() -> void:
	if settings == null:
		return
	var master := float(settings.get_value(["audio", "master"], 1.0))
	AudioServer.set_bus_volume_db(0,
		linear_to_db(maxf(master, 0.0001)))
	for bus_name in BUS_NAMES:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			continue
		var key_path: Array = SETTING_KEYS.get(bus_name, ["audio", "sfx"])
		var v := float(settings.get_value(key_path, 1.0)) * master
		AudioServer.set_bus_volume_db(idx,
			linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(idx, v <= 0.0001)


func refresh() -> void:
	_apply_volumes()


func set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx,
			linear_to_db(maxf(linear, 0.0001)))


func set_bus_mute(bus_name: String, muted: bool) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_mute(idx, muted)


# ---------------------------------------------------------------- players

func _ensure_players() -> void:
	if not _sfx_pool.is_empty():
		return
	if _bgm_player == null:
		_bgm_player = AudioStreamPlayer.new()
		_bgm_player.name = "BGMPlayer"
		_bgm_player.finished.connect(_on_bgm_finished)
		add_child(_bgm_player)
	for i in MAX_SFX_VOICES:
		var p := AudioStreamPlayer.new()
		p.name = "SFX%d" % i
		p.finished.connect(_on_voice_finished.bind(p))
		add_child(p)
		_sfx_pool.append(p)
	for i in MAX_VOICE_VOICES:
		var p := AudioStreamPlayer.new()
		p.name = "Voice%d" % i
		p.finished.connect(_on_voice_finished.bind(p))
		add_child(p)
		_voice_pool.append(p)


func _on_voice_finished(p: AudioStreamPlayer) -> void:
	_one_shots.erase(p)
	if _loop_players.has(p) and p.stream != null:
		p.play()


func _on_bgm_finished() -> void:
	if _loop_players.get(_bgm_player, false):
		_bgm_player.play()
		return
	if _bgm_queue.size() > 0:
		var next_file: String = _bgm_queue.pop_front()
		_play_file_on(_bgm_player, next_file, "BGM", true)
	else:
		var done_id := str(_bgm_asset.get("asset_id", ""))
		_bgm_asset = {}
		_loop_players.erase(_bgm_player)
		if done_id != "":
			stopped.emit(done_id, "BGM")


# ---------------------------------------------------------------- catalog

func media_root() -> String:
	if _media_root != "":
		return _media_root
	var root := OS.get_environment("FFBE_CACHE_ROOT")
	if root == "":
		# repo-level cache_config.json (written by tools/assets/storage)
		var cc := ProjectSettings.globalize_path(
			"res://../cache_config.json")
		if FileAccess.file_exists(cc):
			var cf := FileAccess.open(cc, FileAccess.READ)
			if cf:
				var c = JSON.parse_string(cf.get_as_text())
				if c is Dictionary:
					root = str(c.get("cache_root", ""))
	if root == "":
		var cfg := "res://dev/asset_viewer/config.json"
		if FileAccess.file_exists(cfg):
			var f := FileAccess.open(cfg, FileAccess.READ)
			if f:
				var c = JSON.parse_string(f.get_as_text())
				if c is Dictionary:
					root = str(c.get("cache_root", ""))
	if root == "":
		# repo-local fallback for tests/fixtures
		root = ProjectSettings.globalize_path(
			"res://..").path_join("content-local")
	_media_root = root
	return _media_root


func catalog_path() -> String:
	return media_root().path_join(CATALOG_REL)


func _catalog_dir() -> String:
	return media_root().path_join("audio")


func load_catalog(force := false) -> bool:
	if _catalog_loaded and not force:
		return not _catalog.is_empty()
	_catalog_loaded = true
	_catalog = {}
	_cue_assets.clear()
	_acb_name_assets.clear()
	_asset_by_id.clear()
	var path := catalog_path()
	if not FileAccess.file_exists(path):
		if diagnostics:
			diagnostics.warn("audio catalog missing: %s" % path)
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return false
	_catalog = parsed
	for a in _catalog.get("assets", []):
		_asset_by_id[str(a.get("asset_id"))] = a
		var cn := str(a.get("cue_name", ""))
		if cn != "":
			_cue_assets.get_or_add(cn, []).append(a)
		var acb := str(a.get("acb", ""))
		if acb != "":
			var stem := acb.get_file().get_basename()
			_acb_name_assets.get_or_add(stem, []).append(a)
	# cinematic assets keyed by unit/beast/map for CG bindings
	return true


func catalog_stats() -> Dictionary:
	return _catalog.get("summary", {})


func all_cues() -> Array:
	return _catalog.get("cues", [])


func all_assets() -> Array:
	return _catalog.get("assets", [])


func all_banks() -> Array:
	return _catalog.get("banks", [])


func cinematic_assets() -> Array:
	return _catalog.get("cinematic_assets", [])


func bindings(kind_filter := "") -> Array:
	var out := []
	for b in _catalog.get("bindings", []):
		if kind_filter == "" or str(b.get("kind")) == kind_filter:
			out.append(b)
	return out


func search_cues(query: String, limit := 500) -> Array:
	load_catalog()
	var q := query.strip_edges().to_lower()
	var out := []
	for c in all_cues():
		var name := str(c.get("name", "")).to_lower()
		var cid := str(c.get("cue_id", "")).to_lower()
		if q == "" or q in name or q in cid:
			out.append(c)
			if out.size() >= limit:
				break
	return out


# ---------------------------------------------------------------- resolve

func _abs_media_path(rel: String) -> String:
	if rel == "":
		return ""
	if rel.is_absolute_path() or rel.begins_with("res://") \
			or rel.begins_with("user://"):
		return rel
	return _catalog_dir().path_join(rel)


func _stream_for_file(rel: String):
	var abs := _abs_media_path(rel)
	if abs == "" or not FileAccess.file_exists(abs):
		return null
	if _streams.has(abs):
		return _streams[abs]
	# derived media lives outside res:// — RuntimeLoader is required
	# (ResourceLoader.load only resolves imported project resources)
	var s = null
	if abs.ends_with(".ogg"):
		s = AudioStreamOggVorbis.load_from_file(abs)
	elif abs.ends_with(".wav"):
		s = AudioStreamWAV.load_from_file(abs)
	else:
		s = load(abs)
	if s == null:
		return null
	_streams[abs] = s
	return s


func assets_for_cue(cue_name: String) -> Array:
	load_catalog()
	return _cue_assets.get(cue_name, [])


func assets_for_acb(stem: String) -> Array:
	load_catalog()
	return _acb_name_assets.get(stem, [])


func asset_status(a: Dictionary) -> String:
	var pb = a.get("playback")
	if pb is Dictionary:
		return str(pb.get("status", "pending"))
	return "pending"


func _first_playable_file(a: Dictionary) -> String:
	var pb: Dictionary = a.get("playback", {})
	var files: Dictionary = pb.get("files", {})
	if files.is_empty():
		# legacy single-file shape
		var f := str(pb.get("file", ""))
		return f if asset_status(a).begins_with("decoded") else ""
	if not asset_status(a).begins_with("decoded"):
		return ""
	for part in ["full", "intro", "loop"]:
		if files.has(part) and str(files[part]) != "":
			return str(files[part])
	for k in files.keys():
		if str(files[k]) != "":
			return str(files[k])
	return ""


# ---------------------------------------------------------------- playback

func play_cue(cue_name: String, opts := {}) -> AudioStreamPlayer:
	## Play first decoded asset for a cue name. Returns player or null.
	var assets := assets_for_cue(cue_name)
	for a in assets:
		var p := _play_asset(a, opts)
		if p:
			return p
	missing.emit(cue_name, "no decoded asset for cue")
	return null


func play_asset(asset_id: String, opts := {}) -> AudioStreamPlayer:
	load_catalog()
	var a: Dictionary = _asset_by_id.get(asset_id, {})
	if a.is_empty():
		missing.emit(asset_id, "unknown asset_id")
		return null
	return _play_asset(a, opts)


func _play_asset(a: Dictionary, opts: Dictionary) -> AudioStreamPlayer:
	if _bgm_player == null:
		_ensure_players()
	var rel := _first_playable_file(a)
	if rel == "":
		missing.emit(str(a.get("cue_name", a.get("asset_id"))),
		             "asset not decoded (%s)" % asset_status(a))
		return null
	var bus := str(opts.get("bus", a.get("bus", "SFX")))
	if bus == "Music":
		bus = "BGM"
	var pool: Array[AudioStreamPlayer] = []
	if bus == "Voice":
		pool = _voice_pool
	elif bus in ["SFX", "Ambient", "UI"]:
		pool = _sfx_pool
	var player: AudioStreamPlayer = opts.get("player", null)
	if player == null:
		if bus == "BGM":
			player = _bgm_player
		if player == null:
			var use: Array = pool if pool.size() > 0 else _sfx_pool
			player = _alloc_from(use)
	if player == null:
		return null
	var vol := float(opts.get("volume_db", 0.0))
	var ok := _play_file_on(player, rel, bus, false, vol)
	if not ok:
		return null
	if bus != "BGM":
		_one_shots[player] = str(a.get("cue_name", a.get("asset_id")))
	played.emit(str(a.get("cue_name", a.get("asset_id"))), bus)
	return player


func _alloc_from(pool: Array) -> AudioStreamPlayer:
	var best: AudioStreamPlayer = null
	for p in pool:
		if not p.playing:
			return p
		if best == null or p.get_playback_position() > \
				best.get_playback_position():
			best = p
	return best  # steal the longest-playing voice


func _play_file_on(player: AudioStreamPlayer, rel: String, bus: String,
                   looping := false, volume_db := 0.0) -> bool:
	var s: AudioStream = _stream_for_file(rel)
	if s == null:
		return false
	player.stream = s
	player.bus = bus
	player.volume_db = volume_db
	# emulate loop for formats without native loop points (OGG)
	if looping and not (s is AudioStreamWAV and \
			s.loop_mode != AudioStreamWAV.LOOP_DISABLED):
		_loop_players[player] = true
	else:
		_loop_players.erase(player)
	player.play()
	return true


# ---------------------------------------------------------------- BGM

func play_bgm(cue_name: String, opts := {}) -> bool:
	## Play BGM by cue/stream name or acb stem. Handles intro+loop parts.
	var a := _bgm_asset_for(cue_name)
	if a.is_empty():
		missing.emit(cue_name, "no BGM asset")
		return false
	return _start_bgm(a, opts)


func play_bgm_asset(asset: Dictionary, opts := {}) -> bool:
	return _start_bgm(asset, opts)


func _bgm_asset_for(cue_name: String) -> Dictionary:
	load_catalog()
	var assets := assets_for_cue(cue_name)
	if assets.is_empty():
		assets = assets_for_acb(cue_name)
	for a in assets:
		if str(a.get("category")) == "bgm" or \
				str(a.get("bus")) == "BGM":
			return a
	return assets[0] if not assets.is_empty() else {}


func _start_bgm(a: Dictionary, opts: Dictionary) -> bool:
	if _bgm_player == null:
		_ensure_players()
	_bgm_queue.clear()
	_bgm_asset = a
	var pb: Dictionary = a.get("playback", {})
	var files: Dictionary = pb.get("files", {})
	var first_file := ""
	var loop_file := ""
	if files.has("intro") and str(files.get("intro", "")) != "":
		first_file = str(files["intro"])
		loop_file = str(files.get("loop", ""))
	elif files.has("full") and str(files.get("full", "")) != "":
		first_file = str(files["full"])
	elif files.has("loop") and str(files.get("loop", "")) != "":
		first_file = str(files["loop"])
	else:
		# legacy catalog shape: scan sibling assets by acb+subsong
		var acb := str(a.get("acb", ""))
		var sub := int(a.get("subsong", 0))
		for cand in all_assets():
			if str(cand.get("acb")) != acb or \
					int(cand.get("subsong", -1)) != sub:
				continue
			if not asset_status(cand).begins_with("decoded"):
				continue
			var rel := _first_playable_file(cand)
			if rel == "":
				continue
			if rel.ends_with(".loop.ogg"):
				loop_file = rel
			elif rel.ends_with(".intro.ogg"):
				first_file = rel
			elif first_file == "":
				first_file = rel
	if first_file == "" and loop_file != "":
		first_file = loop_file
		loop_file = ""
	if first_file == "":
		missing.emit(str(a.get("cue_name", "bgm")),
		             "BGM not decoded")
		_bgm_asset = {}
		return false
	if loop_file != "":
		_bgm_queue.append(loop_file)
	var vol := float(opts.get("volume_db", 0.0))
	var ok := _play_file_on(_bgm_player, first_file, "BGM", false, vol)
	# loop emulation is armed only by _play_file_on(looping=true) when
	# the queued .loop.ogg part starts; single-file BGM plays once
	if ok:
		played.emit(str(a.get("cue_name", "bgm")), "BGM")
	return ok


func stop_bgm() -> void:
	_bgm_queue.clear()
	_bgm_player.stop()
	_bgm_asset = {}


func current_bgm() -> Dictionary:
	return _bgm_asset


func is_bgm_playing() -> bool:
	return _bgm_player != null and _bgm_player.playing


# ---------------------------------------------------------------- misc

func stop_cue(cue_name: String) -> int:
	var n := 0
	for p in _one_shots.keys():
		if _one_shots[p] == cue_name:
			p.stop()
			_one_shots.erase(p)
			n += 1
	return n


func stop_all_sfx() -> void:
	for p in _sfx_pool + _voice_pool:
		p.stop()
	_one_shots.clear()


func set_cinematic_audio_enabled(on: bool) -> void:
	## VideoStreamPlayer handles cinematic audio; this only gates the
	## Cinematic bus so muted cinematics stay silent.
	set_bus_mute("Cinematic", not on)
