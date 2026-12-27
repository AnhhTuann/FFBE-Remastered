extends RefCounted
## Only accept the exact offline-validated build, including page and bindings.
const DIGEST = preload("digest.gd")
var effects := {}
var bindings := {}
var texture: Texture2D
var materials := {}


func load_pack(raw := FileAccess.get_file_as_string("res://v2/battle/vfx/spark.json")) -> bool:
	effects.clear()
	bindings.clear()
	texture = null
	if raw.sha256_text() != DIGEST.SHA:
		return false
	var pack: Dictionary = JSON.parse_string(raw)
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(pack.png)) != OK:
		return false
	for item in pack.effects.values():
		if not valid(item, pack.page, image):
			return false
	for key in pack.bindings:
		for entry in pack.bindings[key]:
			if not pack.effects.has(entry.effect_id):
				return false
	texture = ImageTexture.create_from_image(image)
	effects = pack.effects
	bindings = pack.bindings
	for mode in ["alpha","add","premultiplied"]:
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = {"alpha":CanvasItemMaterial.BLEND_MODE_MIX,
			"add":CanvasItemMaterial.BLEND_MODE_ADD,
			"premultiplied":CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA}[mode]
		materials[mode] = mat
	return true


func valid(item: Dictionary, page: String, image: Image) -> bool:
	if image.get_size() != Vector2i(1200,2200) or item.page != page or item.scale <= 0:
		return false
	if item.authorization_status != "AUTHORIZED" or item.source_provider != "original" or item.confidence != "VERIFIED_AUTHORIZED_ASSET":
		return false
	if item.asset_type != "atlas" or item.audio_cue or item.animation_reference:
		return false
	if item.encoding != ("premultiplied" if item.blend_mode == "premultiplied" else "straight"):
		return false
	if item.pivot.size() != 2 or item.pivot.any(func(v):return v < 0 or v > 1):
		return false
	var total := 0
	for f in item.frames:
		if f.size() != 5 or f[4] <= 0 or f[2] != 96 or f[3] != 96:
			return false
		var rect := Rect2i(f[0],f[1],96,96)
		if not Rect2i(Vector2i.ZERO,image.get_size()).encloses(rect.grow(2)):
			return false
		var used := image.get_region(rect.grow(2)).get_used_rect()
		if not used.has_area() or not Rect2i(2,2,96,96).encloses(used) or image.get_pixelv(rect.position).a > 0:
			return false
		total += int(f[4])
	return total == item.duration_ticks


func resolve(key: String, trigger: String) -> Array:
	return bindings.get(key,[]).filter(func(row):return row.trigger == trigger and effects.has(row.effect_id))


func sample(sprite: Sprite2D, item: Dictionary, age: float) -> void:
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.material = materials[item.blend_mode]
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	sprite.centered = false
	for f in item.frames:
		if age < f[4]:
			sprite.region_rect = Rect2(f[0],f[1],f[2],f[3])
			sprite.offset = -Vector2(item.pivot[0]*f[2],item.pivot[1]*f[3])
			return
		age -= f[4]
