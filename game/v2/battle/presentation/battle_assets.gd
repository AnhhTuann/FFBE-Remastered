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


## Optional canonical ID -> directory suffix. Never infer aliases from prefixes.
static var directory_aliases: Dictionary = {}


static func unique_alias(id: String, aliases: Dictionary) -> String:
	var value: Variant = aliases.get(id)
	if not value is String or not valid_suffix(value):
		return ""
	for key in aliases:
		if key == id:
			continue
		# Reject shared targets and a suffix reserved by another canonical ID.
		if aliases[key] == value or parse_id(str(key)).get("native") == value:
			return ""
	return value


static func valid_suffix(value: String) -> bool:
	return not value.is_empty() and value.is_valid_filename() and value not in [".", ".."]


## Exact directories always win. An ambiguous alias never falls through to a prefix.
static func clip_dir_for(canonical_id: String, kind_hint := "") -> String:
	var p := parse_id(canonical_id)
	if p.is_empty():
		return ""
	var kind := kind_hint if kind_hint != "" else str(p.get("kind", ""))
	var native := str(p.get("native", ""))
	if not valid_suffix(native):
		return ""
	# baked subject dirs: unitform__<native> / enemy__<native>
	var subject := kind if kind in ["unitform", "enemy"] else "unitform"
	var dir := baked_root().path_join(
		"%s__%s/main" % [subject, native])
	if DirAccess.dir_exists_absolute(dir):
		return dir
	var alias := unique_alias(canonical_id, directory_aliases)
	if alias != "":
		var alt := baked_root().path_join("%s__%s/main" % [subject, alias])
		if DirAccess.dir_exists_absolute(alt):
			return alt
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


## union_bounds.h of one baked clip (source-pixel content height),
## 0.0 when unavailable. Clip canvases are content-fit per
## animation, so this is the per-clip extent in shared source
## units — NOT a normalized character height.
static func clip_union_height(clip_dir: String, clip: String) -> float:
	if clip_dir == "" or clip == "":
		return 0.0
	var jp := clip_dir.path_join(clip + ".json")
	if not FileAccess.file_exists(jp):
		return 0.0
	var f := FileAccess.open(jp, FileAccess.READ)
	var meta = JSON.parse_string(f.get_as_text()) if f else null
	if not (meta is Dictionary):
		return 0.0
	var u: Dictionary = meta.get("union_bounds", {})
	return float(u.get("h", 0.0))


## Horizontal sprite extents for one baked clip in SOURCE pixels:
## {left, right} = distance from the ground-anchor x to the union
## frame's left/right edges. pivot.x is the canvas bottom-center
## stand point in union-crop space, so left = pivot.x and
## right = union.w - pivot.x. Returns {} when unavailable.
static func clip_horizontal_extent(clip_dir: String, clip: String) \
		-> Dictionary:
	if clip_dir == "" or clip == "":
		return {}
	var jp := clip_dir.path_join(clip + ".json")
	if not FileAccess.file_exists(jp):
		return {}
	var f := FileAccess.open(jp, FileAccess.READ)
	var meta = JSON.parse_string(f.get_as_text()) if f else null
	if not (meta is Dictionary):
		return {}
	var u: Dictionary = meta.get("union_bounds", {})
	var p: Dictionary = meta.get("pivot", {})
	var uw := float(u.get("w", 0.0))
	if uw <= 0.0:
		return {}
	var px := float(p.get("x", uw * 0.5))
	return {"left": px, "right": uw - px}


## Reference horizontal extent for scale normalization: prefers the
## same clip order as reference_clip_height (idle > standby > first).
static func reference_clip_extent(clip_dir: String) -> Dictionary:
	for cand in ["idle", "standby", "ready"]:
		var e := clip_horizontal_extent(clip_dir, cand)
		if not e.is_empty():
			return e
	for clip in available_clips(clip_dir):
		var e2 := clip_horizontal_extent(clip_dir, clip)
		if not e2.is_empty():
			return e2
	return {}


## Reference source-space content height for scale normalization:
## prefers idle, then standby, then the first available clip.
## Returns 0.0 when nothing measurable exists.
static func reference_clip_height(clip_dir: String) -> float:
	for cand in ["idle", "standby", "ready"]:
		var h := clip_union_height(clip_dir, cand)
		if h > 0.0:
			return h
	for clip in available_clips(clip_dir):
		var h2 := clip_union_height(clip_dir, clip)
		if h2 > 0.0:
			return h2
	return 0.0


static var _foot_lift_cache := {}


## V2.12D.3: per-subject feet anchor in SOURCE pixels — the number of
## fully-transparent rows between a frame's bottom edge and its
## lowest opaque pixel, measured on the subject's idle-family clip
## (idle > standby > ready > first available). Median across frames.
## Returns -1.0 when nothing measurable exists. Cached per clip_dir.
static func foot_lift_for(clip_dir: String) -> float:
	if clip_dir == "":
		return -1.0
	if _foot_lift_cache.has(clip_dir):
		return float(_foot_lift_cache[clip_dir])
	var result := -1.0
	var clip := ""
	for cand in ["idle", "standby", "ready"]:
		if FileAccess.file_exists(
				clip_dir.path_join(cand + ".json")):
			clip = cand
			break
	if clip == "":
		var clips := available_clips(clip_dir)
		clip = str(clips[0]) if not clips.is_empty() else ""
	if clip != "":
		result = _measure_foot_lift(clip_dir, clip)
	_foot_lift_cache[clip_dir] = result
	return result


static var _idle_sizes := {}
static var _ink := {}


static func ink_rect(dir: String, clip: String, region: Rect2) -> Rect2:
	return _ink.get(dir,{}).get(clip,{}).get(region,Rect2())


static func idle_body_size(clip_dir: String) -> Vector2:
	foot_lift_for(clip_dir)
	return _idle_sizes.get(clip_dir, Vector2.ZERO)


static func _measure_foot_lift(clip_dir: String, clip: String) -> float:
	var jp := clip_dir.path_join(clip + ".json")
	var f := FileAccess.open(jp, FileAccess.READ)
	var meta = JSON.parse_string(f.get_as_text()) if f else null
	if not (meta is Dictionary):
		return -1.0
	var frames: Array = meta.get("frames", [])
	if frames.is_empty():
		return -1.0
	var jdir := jp.get_base_dir()
	var pfiles: Array = meta.get("page_files", [])
	if pfiles.is_empty():
		pfiles = [clip + ".png"]
	var pages := {}
	var lifts: Array = []
	for fr in frames:
		if bool(fr.get("empty", false)):
			continue
		var pg := int(fr.get("page", 0))
		if not pages.has(pg):
			var pf := str(pfiles[pg]) if pg < pfiles.size() \
				else ""
			var img := Image.load_from_file(jdir.path_join(pf)) \
				if pf != "" else null
			pages[pg] = img
		var img: Image = pages[pg]
		if img == null:
			continue
		var x0 := int(fr.get("x", 0))
		var y0 := int(fr.get("y", 0))
		var w := int(fr.get("w", 0))
		var h := int(fr.get("h", 0))
		var region := Rect2i(x0, y0, w, h)
		if not region.has_area() or not Rect2i(Vector2i.ZERO, img.get_size()).encloses(region):
			continue
		var used := img.get_region(region).get_used_rect()
		if not used.has_area():
			continue
		_ink.get_or_add(clip_dir,{}).get_or_add(clip,{})[Rect2(region)] = Rect2(
			Vector2(used.position)/Vector2(region.size),Vector2(used.size)/Vector2(region.size))
		var prior: Vector2 = _idle_sizes.get(clip_dir, Vector2.ZERO)
		_idle_sizes[clip_dir] = prior.max(Vector2(used.size))
		# Ignore very faint alpha when determining the contact line.
		for yy in range(used.end.y - 1, used.position.y - 1, -1):
			var found := false
			for xx in range(used.position.x, used.end.x):
				if img.get_pixel(x0 + xx, y0 + yy).a > 0.09:
					found = true
					break
			if found:
				lifts.append(float(h - 1 - yy))
				break
	if lifts.is_empty():
		return -1.0
	lifts.sort()
	return lifts[lifts.size() / 2]


## Battle background directory (daddyraegen FFBE-Data archive).
static func battle_bg_dir() -> String:
	var dr := data_root()
	if dr == "":
		return ""
	return dr.path_join("archives/daddyraegen/f82d603/battle_bg")


## Canonical background stem regex equivalent: stems look like
## "battle_bg_0001_01"; extra "_N"/"_NN" suffixes mark SSBP texture
## LAYERS, not standalone backgrounds. Named specials
## (forest.jpg, battle_bg_black.png, battle_bg_9001_04old_04.jpg…)
## are their own stems.
static func _is_layer_file(fn: String) -> bool:
	var base := fn.get_basename()
	# battle_bg_NNNN_VV_L[_L] -> layer; battle_bg_NNNN_VV -> base
	if not base.begins_with("battle_bg_"):
		return false
	var tail := base.trim_prefix("battle_bg_")
	var segs := tail.split("_")
	# canonical stem is <digits>_<digits>; anything else
	# (battle_bg_9001_04old_04, named specials) is its own stem
	if segs.size() < 2 or not segs[0].is_valid_int() \
			or not segs[1].is_valid_int():
		return false
	if segs.size() == 2:
		return false
	for s in segs.slice(2):
		if not s.is_valid_int():
			return false
	return true


## True when `fn` is a composite (base) image rather than an SSBP
## layer fragment: <stem>.jpg/.jpeg always composite; <stem>.png is
## composite only when it carries no extra layer suffix.
static func _is_composite_file(fn: String) -> bool:
	var low := fn.to_lower()
	if low.ends_with(".jpg") or low.ends_with(".jpeg"):
		return true
	if low.ends_with(".png"):
		return not _is_layer_file(fn)
	return false


## Full catalog of usable battle backgrounds.
## Returns Array of {key, stem, path, kind, animated, label} sorted by
## stem. Only composite images are listed — RGBA layer fragments and
## ssbp-only stems are excluded (composition offsets unverified).
static func battle_bg_catalog() -> Array:
	var out: Array = []
	var dir := battle_bg_dir()
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return out
	var d := DirAccess.open(dir)
	if d == null:
		return out
	# group composite candidates per stem; prefer .jpg over .png so a
	# corrupt/overlay PNG never shadows the flattened JPEG composite
	var by_stem := {}
	var ssbp := {}
	for fn in d.get_files():
		var low := fn.to_lower()
		if _is_composite_file(fn):
			var stem := fn.get_basename()
			var cur: String = by_stem.get(stem, "")
			if cur == "" or (cur.to_lower().ends_with(".png")
					and (low.ends_with(".jpg")
						or low.ends_with(".jpeg"))):
				by_stem[stem] = fn
		elif low.ends_with(".ssbp"):
			ssbp[fn.get_basename()] = true
	var stems := by_stem.keys()
	stems.sort()
	for stem in stems:
		var fn: String = by_stem[stem]
		var kind := "jpg" if fn.to_lower().ends_with(".jpg") \
			or fn.to_lower().ends_with(".jpeg") else "png"
		# PNG composites can still be mostly-transparent overlays
		# (e.g. battle_bg_chocobo*.png) — sample alpha and exclude
		# anything under 60% opaque; it is not a background.
		if kind == "png" and not _image_mostly_opaque(
				dir.path_join(fn)):
			continue
		out.append({
			"key": "battlebg:%s" % stem,
			"stem": stem,
			"path": dir.path_join(fn),
			"kind": kind,
			"animated": ssbp.has(stem),
			"label": stem.replace("_", " "),
		})
	return out


## Load an image tolerating mislabeled extensions: a number of
## "*.png" files in the battle_bg dump are actually JPEG data
## (verified via magic bytes). Godot selects the loader by extension,
## so sniff the header and use the JPEG decoder when needed.
static func load_image_flexible(path: String) -> Image:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var head := f.get_buffer(3)
	f.close()
	if head.size() >= 2 and head[0] == 0xFF and head[1] == 0xD8:
		var img := Image.new()
		if img.load_jpg_from_buffer(
				FileAccess.get_file_as_bytes(path)) == OK:
			return img
		return null
	return Image.load_from_file(path)


## Sampled alpha-coverage check for image "composites": returns true
## when >=60% of sampled pixels are (nearly) opaque. Used to reject
## transparent sprite overlays misfiled among backgrounds.
static func _image_mostly_opaque(path: String) -> bool:
	var img := load_image_flexible(path)
	if img == null:
		return false
	if img.detect_alpha() == Image.ALPHA_NONE:
		return true
	var w := img.get_width()
	var h := img.get_height()
	var step := maxi(1, int(sqrt(float(w * h)) / 400.0))
	var total := 0
	var opaque := 0
	for y in range(0, h, step):
		for x in range(0, w, step):
			var c := img.get_pixel(x, y)
			total += 1
			if c.a >= 0.6:
				opaque += 1
	return total > 0 and float(opaque) / float(total) >= 0.6


## Preferred composite path for a background stem/name.
## `preferred` may be a battlebg key ("battlebg:battle_bg_0001_01"),
## a stem, a file name, or an absolute/relative path. Resolution:
##   <stem>.jpg -> <stem>.png (base only, never _N layers).
## Returns "" when unavailable.
static func battle_bg_path(preferred := "") -> String:
	var dir := battle_bg_dir()
	if preferred != "":
		var name := preferred
		if name.begins_with("battlebg:"):
			name = name.trim_prefix("battlebg:")
		if name.get_extension() == "":
			# stem or bare name -> prefer flattened jpg composite,
			# then base png. Never a _N layer fragment.
			for cand in [name + ".jpg", name + ".jpeg",
					name + ".png"]:
				if dir != "" and FileAccess.file_exists(
						dir.path_join(cand)):
					return dir.path_join(cand)
			# maybe preferred already contains an extension-less
			# path fragment or a full path
			if FileAccess.file_exists(name):
				return name
			var g := ProjectSettings.globalize_path(name)
			if FileAccess.file_exists(g):
				return g
		else:
			# explicit file name / path — honor it, but reject bare
			# layer fragments when a composite sibling exists
			var base := name.get_basename()
			if dir != "" and _is_layer_file(base) \
					and not _is_composite_file(name.get_file()):
				var composite_stem := ""
				var segs := base.trim_prefix("battle_bg_") \
					.split("_")
				if segs.size() >= 2:
					composite_stem = "battle_bg_%s_%s" % [
						segs[0], segs[1]]
				if composite_stem != "":
					for cand in [composite_stem + ".jpg",
							composite_stem + ".jpeg",
							composite_stem + ".png"]:
						var p := dir.path_join(cand)
						if FileAccess.file_exists(p):
							return p
			for cand in [name, dir.path_join(name) \
					if dir != "" else ""]:
				if cand != "" and FileAccess.file_exists(cand):
					return cand
				var g := ProjectSettings.globalize_path(cand)
				if FileAccess.file_exists(g):
					return g
	# default: first catalog composite (deterministic order)
	var cat := battle_bg_catalog()
	if not cat.is_empty():
		return str(cat[0].get("path", ""))
	return ""
