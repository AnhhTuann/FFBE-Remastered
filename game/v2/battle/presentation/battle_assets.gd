class_name V2BattleAssets
extends RefCounted
## Battle presentation asset resolution (V2.12D).
##
## Locates real FFBE baked animation clips, battle backgrounds and
## verifies availability. All third-party assets live in the local
## FFBE cache/data roots (FFBE_CACHE_ROOT / FFBE-Data) — they are
## local-only research data, never committed to Git.
##
## Resolution order for unit clips:
##   1. <cache>/viewer/baked/<kind>__<native>/main/  (real FFBE clips)
##   2. res://v2/data/synthetic_pack/anim/<native>   (project-owned
##      synthetic fallback, clearly labeled)
## When neither exists the caller gets "" and must render an explicit
## placeholder — never silently substitute unrelated artwork.

const BAKED_REL := "viewer/baked"
const SYNTHETIC_ANIM := "res://v2/data/synthetic_pack/anim"


## Cache root — same fallback chain as V2AudioManager.media_root():
## FFBE_CACHE_ROOT env -> repo cache_config.json -> viewer config ->
## content-local.
static func cache_root() -> String:
	var root := OS.get_environment("FFBE_CACHE_ROOT")
	if root == "":
		var cc := ProjectSettings.globalize_path("res://../cache_config.json")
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
		root = ProjectSettings.globalize_path("res://..").path_join(
			"content-local")
	return root


## FFBE-Data root (raw acquired archives) from cache_config.json.
static func data_root() -> String:
	var cc := ProjectSettings.globalize_path("res://../cache_config.json")
	if FileAccess.file_exists(cc):
		var cf := FileAccess.open(cc, FileAccess.READ)
		if cf:
			var c = JSON.parse_string(cf.get_as_text())
			if c is Dictionary:
				return str(c.get("data_root", ""))
	return ""


static func baked_root() -> String:
	return cache_root().path_join(BAKED_REL)


## Parse a canonical id "kind:REGION:native@form" ->
## {kind, region, native, form}.
static func parse_id(id: String) -> Dictionary:
	var parts := id.split(":")
	if parts.size() < 3:
		return {}
	var native_part := parts[2]
	var at := native_part.find("@")
	return {
		"kind": parts[0],
		"region": parts[1],
		"native": native_part.substr(0, at) if at >= 0 \
			else native_part,
		"form": native_part.substr(at + 1) if at >= 0 else "",
	}


## Directory containing <anim>.json + page PNGs for a battle unit.
## `kind_hint` is "unitform" or "enemy" (baked subject kind).
## Returns "" when nothing usable exists.
static func clip_dir_for(canonical_id: String, kind_hint := "") -> String:
	var p := parse_id(canonical_id)
	if p.is_empty():
		return ""
	var kind := kind_hint if kind_hint != "" else str(p.get("kind", ""))
	var native := str(p.get("native", ""))
	if native == "":
		return ""
	# baked subject dirs: unitform__<native> / enemy__<native>
	var subject := kind if kind in ["unitform", "enemy"] else "unitform"
	var dir := baked_root().path_join(
		"%s__%s/main" % [subject, native])
	if DirAccess.dir_exists_absolute(dir):
		return dir
	# synthetic project-owned fallback (Ember/Dawn demo units)
	var syn := SYNTHETIC_ANIM.path_join(native)
	if DirAccess.dir_exists_absolute(
			ProjectSettings.globalize_path(syn)):
		return syn
	return ""


## True when the resolved clips are real FFBE baked assets (vs the
## synthetic fallback) — used for honest placeholder labeling.
static func is_real_ffbe_clip_dir(dir: String) -> bool:
	return dir != "" and dir.begins_with(baked_root())


## List baked animation basenames available in a clip dir.
static func available_clips(dir: String) -> Array:
	var out: Array = []
	if dir == "":
		return out
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for fn in d.get_files():
		if fn.ends_with(".json"):
			out.append(fn.get_basename())
	out.sort()
	return out


## Battle background image path. `preferred` may be a battlebg key
## ("battlebg:battle_bg_0001_01"), a file name, or an absolute/relative
## path. Returns "" when unavailable.
static func battle_bg_path(preferred := "") -> String:
	var bg_dir := ""
	var dr := data_root()
	if dr != "":
		bg_dir = dr.path_join(
			"archives/daddyraegen/f82d603/battle_bg")
	if preferred != "":
		# explicit path or battlebg key
		var name := preferred
		if name.begins_with("battlebg:"):
			name = name.trim_prefix("battlebg:")
		if name.get_extension() == "":
			name += ".png"
		for cand in [name, bg_dir.path_join(name) \
				if bg_dir != "" else ""]:
			if cand != "" and FileAccess.file_exists(cand):
				return cand
			var g := ProjectSettings.globalize_path(cand)
			if FileAccess.file_exists(g):
				return g
	# default: first available battle bg (deterministic order)
	if bg_dir != "" and DirAccess.dir_exists_absolute(bg_dir):
		var names := []
		var d := DirAccess.open(bg_dir)
		if d:
			for fn in d.get_files():
				if fn.ends_with(".png"):
					names.append(fn)
			names.sort()
			if not names.is_empty():
				return bg_dir.path_join(names[0])
	return ""
