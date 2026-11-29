class_name CombatVfxPresenter
extends Node2D
## Visual-only bounded flipbooks. No damage, RNG, inventory or network mutations.

const ROOT := "res://src/presentation/ship/pilot_atlases/combat_vfx/"
const MAX_SHOTS := 24
const MAX_DURATION := 2.4
const FALLBACK_CELL := 100.0
var _manifest: Dictionary = {}
var _textures: Dictionary = {}
var _shots: Array[Dictionary] = []
var _last_sequence := 0
var _sprite_lookup: Callable
var _front: Node2D
var _rear: Node2D


func _ready() -> void:
	_rear = Node2D.new()
	_rear.z_index = -1
	add_child(_rear)
	_rear.draw.connect(func() -> void: _draw_layer(_rear, true))
	_front = Node2D.new()
	_front.z_index = 1
	add_child(_front)
	_front.draw.connect(func() -> void: _draw_layer(_front, false))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_process(false)


func bind(authority: CombatAuthority, sprite_lookup: Callable) -> bool:
	var path := ROOT + "catalog.tres"
	if not ResourceLoader.exists(path, "Resource"):
		return false
	var catalog := load(path) as CombatVfxCatalog
	if catalog == null:
		return false
	var parsed: Variant = JSON.parse_string(catalog.manifest_json)
	if not parsed is Dictionary or not parsed.has("atlases") or not parsed.has("presets"):
		return false
	var textures := {}
	for key: String in parsed["atlases"]:
		var file := ROOT + str(parsed["atlases"][key]["file"])
		if not ResourceLoader.exists(file, "Texture2D"):
			return false
		var texture := load(file) as Texture2D
		if texture == null:
			return false
		textures[key] = texture
	_manifest = parsed
	_textures = textures
	_sprite_lookup = sprite_lookup
	_last_sequence = authority.sequence_id()
	authority.attack_resolved.connect(_on_attack)
	return true


func ready_for_effects() -> bool:
	return not _textures.is_empty()


func active_count() -> int:
	return _shots.size()


func active_mount_count() -> int:
	var count := 0
	for shot: Dictionary in _shots:
		if not (shot["mount"] as Dictionary).is_empty():
			count += 1
	return count


func clear_effects() -> void:
	_shots.clear()
	set_process(false)
	if is_instance_valid(_front):
		_front.queue_redraw()
		_rear.queue_redraw()


func _sprite(id: String) -> Sprite2D:
	if _sprite_lookup.is_valid():
		return _sprite_lookup.call(id) as Sprite2D
	return null


static func _cell(sprite: Sprite2D) -> float:
	if is_instance_valid(sprite) and sprite.texture != null and sprite.hframes > 0:
		return float(sprite.texture.get_width()) / sprite.hframes * sprite.global_scale.abs().x
	return FALLBACK_CELL


func _mount(sprite: Sprite2D, destination: Vector2, center: Vector2) -> Dictionary:
	if not is_instance_valid(sprite) or sprite.texture == null:
		return {}
	var frames: Array = _manifest.get("gun_mounts", {}).get(str(sprite.name), [])
	if sprite.frame < 0 or sprite.frame >= frames.size():
		return {}
	var cell := float(sprite.texture.get_width()) / sprite.hframes
	# Transform the authored frame-local points with the exact residual sprite
	# rotation/scale, then align to the authoritative center (render may lag a tick).
	var desired := (destination - center).normalized()
	var best := 0.5
	var result := {}
	for gun: Dictionary in frames[sprite.frame]:
		var p: Array = gun["p"]
		var q: Array = gun["q"]
		var a := sprite.to_global((Vector2(p[0], p[1]) - Vector2(0.5, 0.5)) * cell)
		var b := sprite.to_global((Vector2(q[0], q[1]) - Vector2(0.5, 0.5)) * cell)
		var direction := (b - a).normalized()
		var score := desired.dot(direction)
		if score > best:
			best = score
			result = {"position": center + a - sprite.global_position, "direction": direction, "rear": gun["rear"]}
	return result


func _on_attack(event: Dictionary) -> void:
	var sequence := int(event["sequence_id"])
	if sequence <= _last_sequence:
		return
	_last_sequence = sequence
	var from := Vector2(event["origin_x"], event["origin_y"])
	var target := Vector2(event["target_x"], event["target_y"])
	var cannon: bool = event["kind"] == CombatAuthority.FIRE
	var hit := bool(event["hit"])
	var attacker := _sprite(str(event["attacker_id"]))
	var cell := _cell(attacker)
	var target_cell := _cell(_sprite(str(event["target_id"])))
	var mount := _mount(attacker, target, from) if cannon else {}
	var start: Vector2 = mount.get("position", from)
	var direction := (target - start).normalized()
	if direction.is_zero_approx():
		return
	if not hit:
		# A miss travels past the hull rather than producing an impact on it.
		var side := 1.0 if sequence % 2 == 0 else -1.0
		target += direction * (target_cell * 0.35) + direction.orthogonal() * side * maxf(18.0, target_cell * 0.45)
	var flight := clampf(start.distance_to(target) / 420.0, 0.08, 0.8)
	if _shots.size() >= MAX_SHOTS:
		_shots.pop_front()
	_shots.append({"age": 0.0, "start": to_local(start), "target": to_local(target),
		"flight": flight, "cannon": cannon, "hit": hit, "mount": mount, "direction": direction,
		"cell": cell, "target_cell": target_cell})
	set_process(true)
	_front.queue_redraw()
	_rear.queue_redraw()


func _process(delta: float) -> void:
	for i in range(_shots.size() - 1, -1, -1):
		_shots[i]["age"] = float(_shots[i]["age"]) + maxf(0.0, delta)
		if float(_shots[i]["age"]) >= MAX_DURATION:
			_shots.remove_at(i)
	_front.queue_redraw()
	_rear.queue_redraw()
	if _shots.is_empty():
		set_process(false)


static func frame_region(atlas: Dictionary, frame: int) -> Rect2:
	var columns := int(atlas["columns"])
	var size := Vector2(atlas["frame_width"], atlas["frame_height"])
	return Rect2(Vector2(posmod(frame, columns), floori(float(frame) / columns)) * size, size)


func _flipbook(canvas: Node2D, name: String, frame: int, position: Vector2, size: Vector2, alpha: float, angle := 0.0) -> void:
	if alpha <= 0.001:
		return
	var atlas: Dictionary = _manifest["atlases"][name]
	frame = clampi(frame, 0, int(atlas["frames"]) - 1)
	var anchor: Array = atlas["anchors"][frame]
	var rect := Rect2(-Vector2(anchor[0], anchor[1]) * size, size)
	canvas.draw_set_transform(position, angle)
	canvas.draw_texture_rect_region(_textures[name], rect, frame_region(atlas, frame), Color(1, 1, 1, alpha))
	canvas.draw_set_transform(Vector2.ZERO)


func _muzzle(canvas: Node2D, shot: Dictionary, age: float) -> void:
	var mount: Dictionary = shot["mount"]
	var direction: Vector2 = mount["direction"]
	var factor := float(shot["cell"]) / float(_manifest["reference_cell_px"])
	var point: Vector2 = shot["start"]
	var presets: Dictionary = _manifest["presets"]
	for key in ["muzzle_flash", "powder_smoke", "smoke_trail"]:
		var p: Dictionary = presets[key]
		var elapsed := age - float(p["start_s"])
		if elapsed < 0.0 or elapsed >= float(p["duration_s"]):
			continue
		var u := elapsed / float(p["duration_s"])
		var sizes: Array = p["size_px"]
		var size := Vector2(sizes[0][0], sizes[0][1]).lerp(Vector2(sizes[1][0], sizes[1][1]), u) * factor
		var offsets: Array = p["offset_px"]
		var alpha := 0.0
		match key:
			"muzzle_flash":
				alpha = lerpf(float(p["opacity"][0]), float(p["opacity"][1]), u)
			"powder_smoke":
				alpha = 0.88 * (1.0 - pow(u, 2.5))
			"smoke_trail":
				alpha = 0.36 * sin(PI * u)
		_flipbook(canvas, str(p["atlas"]), floori(u * float(p["frame_multiplier"])),
			point + direction * lerpf(float(offsets[0]), float(offsets[1]), u) * factor,
			size, alpha, direction.angle() + PI * 0.5)


func _draw_layer(canvas: Node2D, rear: bool) -> void:
	for shot: Dictionary in _shots:
		var age := float(shot["age"])
		var flight := float(shot["flight"])
		var mount: Dictionary = shot["mount"]
		var start: Vector2 = shot["start"]
		var target: Vector2 = shot["target"]
		var cannon := bool(shot["cannon"])
		if not mount.is_empty() and bool(mount["rear"]) == rear:
			_muzzle(canvas, shot, age)
		var projectile_rear := not mount.is_empty() and bool(mount["rear"])
		if age < flight and projectile_rear == rear:
			var u := age / flight
			var position := start.lerp(target, u)
			var direction := (target - start).normalized()
			if cannon:
				canvas.draw_line(position - direction * 8.0, position, Color(0.88, 0.76, 0.48, 0.58), 1.4, true)
				canvas.draw_circle(position, 2.2, Color(0.17, 0.15, 0.12))
			else:
				canvas.draw_line(position - direction * 11.0, position, Color(0.77, 0.78, 0.69), 2.0, true)
		if rear or age < flight or not bool(shot["hit"]):
			continue
		var elapsed := age - flight
		var preset: Dictionary = _manifest["presets"]["hit"]
		var duration := float(preset["duration_s"])
		if cannon and elapsed < duration:
			var size_px: Array = preset["size_px"]
			var size := Vector2(size_px[0], size_px[1]) * (float(shot["target_cell"]) / float(_manifest["reference_cell_px"]))
			_flipbook(canvas, str(preset["atlas"]), floori(elapsed / duration * float(preset["frame_multiplier"])), target, size, 1.0)
		elif not cannon and elapsed < 0.35:
			var u := elapsed / 0.35
			canvas.draw_arc(target, lerpf(3.0, 12.0, u), 0.0, TAU, 16, Color(0.72, 0.9, 0.93, (1.0 - u) * 0.7), 1.2, true)
