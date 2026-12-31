extends "res://ui/duel_hud.gd"
## Inherits DuelHud's type and signals so the match can swap the packed scene.

const Tuning := preload("res://core/tuning.gd")
const Icons := preload("res://ui/visor/visor_icons.gd")
const Glass := preload("res://ui/visor/visor_glass.gdshader")

const BONE := Color("#dedbd0")
const BRASS := Color("#c5a77a")
const RUST := Color("#f09b83")
const INK := Color(0.024, 0.028, 0.029, 0.92)
const HAIRLINE := Color(0.68, 0.64, 0.55, 0.26)
const PLATE := Color(0.056, 0.062, 0.063, 0.76)
const FULL_HP := 150
const REST_ALPHA := 0.62
const FADE_DELAY := 0.65
const STEEL := Color("#e4ebef")
const SELECT_TIME := 0.16
const HEALTH_SEATS := [&"bar0", &"bar1", &"bar2", &"bar3", &"bar4", &"bar5"]
const WEAPON_SEATS := [&"primary", &"sidearm", &"blade"]
const WEAPON_ICONS := [&"rifle", &"sniper", &"pistol", &"knife"]
## The glass bend, shared with the shader. The middle is untouched.
const CLEAR_ZONE := 0.55
const BEND := Vector2(0.032, 0.115)
## Turn blur: the same smear at any frame rate, and none for jumps.
const SHUTTER := 0.0055
const STILL_RATE := 0.05 # Radians per second.
const JUMP_ANGLE := 0.35 # Radians in one frame.
const JUMP_DISTANCE := 2.0 # Metres in one frame.
const LONG_FRAME := 0.1
const MASK_SHARE := 0.25
## Instruments hug the bottom corners: corner (-1 left), distance inwards, size.
const EDGE := Vector2(36, 33) # Outermost instrument from the side and the bottom.
const RISE := 17.0 # How far the corner end of each row lifts.
const SPAN := 180.0
const SEATS := {
	&"charge": [-1, 0.0, Vector2(40, 40)],
	&"grip": [-1, 31.0, Vector2(19, 19)],
	&"health": [-1, 58.0, Vector2(20, 20)],
	&"bar0": [-1, 79.0, Vector2(12, 11)],
	&"bar1": [-1, 93.0, Vector2(12, 11)],
	&"bar2": [-1, 107.0, Vector2(12, 11)],
	&"bar3": [-1, 121.0, Vector2(12, 11)],
	&"bar4": [-1, 135.0, Vector2(12, 11)],
	&"bar5": [-1, 149.0, Vector2(12, 11)],
	&"primary": [1, 108.0, Vector2(52, 62)],
	&"sidearm": [1, 54.0, Vector2(52, 62)],
	&"blade": [1, 0.0, Vector2(52, 62)],
}

var _layout := Control.new()
var _pass := Control.new()
var _glass := ShaderMaterial.new()
var _held := SubViewport.new() # Small mask of everything fixed to the camera.
var _held_shape := Node2D.new()
var _held_meshes: Array[Node] = []
var _camera_id := 0
var _camera_pose: Transform3D
var _frame_usec := 0
var _frames := 0
var _skip_blur := 0
var _instruments := Control.new()
var _weapons := Control.new()
var _switch_glint := Polygon2D.new()
var _marks := Control.new()
var _backing := Control.new()
var _font: Font = ThemeDB.fallback_font
var _view := Vector2(1280.0, 720.0)
var _charge := 1.0
var _health_age := FADE_DELAY + 0.6
var _charge_age := FADE_DELAY + 0.6
var _grip := false
var _ads := false
var _scoped := false
var _primary: int = Tuning.Weapon.RIFLE
var _weapon: int = Tuning.Weapon.RIFLE
var _magazines := PackedInt32Array([
	Tuning.WEAPONS[Tuning.Weapon.RIFLE]["magazine"], Tuning.WEAPONS[Tuning.Weapon.SNIPER]["magazine"],
	Tuning.WEAPONS[Tuning.Weapon.PISTOL]["magazine"], 0,
])
var _ammo_text := ""
var _switch_left := 0.0
var _latch_shape := PackedVector2Array([Vector2(-20, -29), Vector2(-16, -32),
	Vector2(20, -32), Vector2(16, -29)])
var _health_track := PackedVector2Array([Vector2(-6, 5.5), Vector2(-6, -2.5),
	Vector2(-3, -5.5), Vector2(6, -5.5), Vector2(6, 2.5), Vector2(3, 5.5)])
var _slot_plate := PackedVector2Array([Vector2(-25, -22), Vector2(-19, -28),
	Vector2(25, -28), Vector2(25, 20), Vector2(19, 26), Vector2(-25, 26)])
var _slot_edge := PackedVector2Array([Vector2(-25, -22), Vector2(-19, -28), Vector2(25, -28)])
var _glint_home := Vector2.ZERO
var _spread_gap := 4.0 # from the middle to each crosshair bar
var _reload_elapsed := 0.0
var _reload_fraction := 0.0
var _use_reload_clock := false
var _state_icon: StringName = &"waiting"
var _banner_icon: StringName
var _fallback := ""
var _clock := ""
var _score := ""
var _result_icon: StringName
var _rematch_action: Button
var _intro := preload("res://ui/intro_banner.gd").new()
var _leave_action: Button


func _ready() -> void:
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layout)
	# The engine copies the screen for hint_screen_texture just before the glass draws, after the
	# wind layer; an explicit BackBufferCopy only added a second full-screen copy.
	_glass.shader = Glass
	_held.disable_3d = true
	_held.transparent_bg = true
	_held.add_child(_held_shape)
	if _synced():
		_held.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_held)
	_glass.set_shader_parameter("clear_zone", CLEAR_ZONE)
	_glass.set_shader_parameter("bend", BEND)
	_glass.set_shader_parameter("held", _held.get_texture())
	_pass.material = _glass
	_add_surface(_pass, func() -> void: _pass.draw_rect(Rect2(Vector2.ZERO, _view), Color.WHITE))
	RenderingServer.frame_pre_draw.connect(_track_camera)
	_add_surface(_backing, _draw_backing)
	_add_surface(_instruments, _draw_instruments)
	_add_surface(_weapons, _draw_weapon_strip)
	_switch_glint.polygon = _latch_shape
	_switch_glint.color = Color("#fff0c7")
	_switch_glint.hide()
	_layout.add_child(_switch_glint)
	_add_surface(_marks, _draw_marks)
	_layout.add_child(_intro)
	_rematch_action = _action("Rematch", _on_rematch_pressed)
	_leave_action = _action("Leave", func() -> void: leave_pressed.emit())
	set_primary(Settings.primary)
	_sync_weapon_ammo()
	_switch_left = 0.0
	_switch_glint.hide()
	get_viewport().size_changed.connect(_resize)
	_resize()
	_update_actions()


func _add_surface(surface: Control, paint: Callable) -> void:
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(surface)
	surface.draw.connect(paint)


func _action(action_name: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = action_name
	button.accessibility_name = action_name
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(56, 38)
	button.size = button.custom_minimum_size
	for style: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		button.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	_layout.add_child(button)
	button.pressed.connect(callback)
	button.mouse_entered.connect(_instruments.queue_redraw)
	button.mouse_exited.connect(_instruments.queue_redraw)
	button.focus_entered.connect(_instruments.queue_redraw)
	button.focus_exited.connect(_instruments.queue_redraw)
	return button


func _resize() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var zoom := minf(viewport_size.x / 1280.0, viewport_size.y / 720.0)
	if zoom <= 0.0:
		return
	_layout.scale = Vector2.ONE * zoom
	_fit(viewport_size / zoom)
	_update_actions()
	_backing.queue_redraw()
	_instruments.queue_redraw()
	_weapons.queue_redraw()
	_position_glint()
	_marks.queue_redraw()


func _fit(view: Vector2) -> void:
	_view = view
	_intro.size.x = view.x
	_pass.queue_redraw()
	_held.size = Vector2i((view * MASK_SHARE).round()).maxi(2)


## The point of the world picture the glass shows at a point. Mirrors the shader.
static func glass_source(point: Vector2, view: Vector2) -> Vector2:
	var from_middle := point / view - Vector2(0.5, 0.5)
	var ramp := clampf((absf(from_middle.x) * 2.0 - CLEAR_ZONE) / (1.0 - CLEAR_ZONE), 0.0, 1.0)
	if ramp <= 0.0:
		return point
	return view * (Vector2(0.5, 0.5) + from_middle * (Vector2.ONE - BEND * ramp * ramp))


## The shader's contrast and black lift on one channel.
static func graded(value: float) -> float:
	var curved := lerpf(value, value * value * (3.0 - 2.0 * value), 0.20)
	return curved * (1.0 - 0.014) + 0.014


## How far the camera turned during one shutter time; identity means no blur.
static func blur_turn(before: Transform3D, after: Transform3D, delta: float, ads: bool) -> Basis:
	if ads or delta <= 0.0 or delta > LONG_FRAME or before.origin.distance_to(after.origin) > JUMP_DISTANCE:
		return Basis.IDENTITY
	var turned := (before.basis.orthonormalized().inverse() * after.basis.orthonormalized()).get_rotation_quaternion()
	if turned.w < 0.0:
		turned = -turned
	var angle := turned.get_angle()
	if angle < STILL_RATE * delta or angle > JUMP_ANGLE:
		return Basis.IDENTITY
	return Basis(turned.get_axis().normalized(), angle * SHUTTER / delta)


# Runs after every node has moved the camera, just before the frame is drawn.
func _track_camera() -> void:
	var now := Time.get_ticks_usec()
	var delta := (now - _frame_usec) / 1000000.0
	_frame_usec = now
	var camera := get_viewport().get_camera_3d()
	var turn := Basis.IDENTITY
	if camera == null or not visible or not Settings.motion_blur:
		_camera_id = 0
	else:
		var pose := camera.get_global_transform_interpolated()
		if camera.get_instance_id() == _camera_id and _skip_blur == 0:
			turn = blur_turn(_camera_pose, pose, delta, _ads)
		else:
			_held_meshes.clear()
		_camera_id = camera.get_instance_id()
		_camera_pose = pose
		_skip_blur = maxi(_skip_blur - 1, 0)
	var blurring := turn != Basis.IDENTITY
	_glass.set_shader_parameter("blurring", blurring)
	if not blurring:
		return
	var tall := tan(deg_to_rad(camera.fov * 0.5))
	var lens := Vector2(tall * _view.x / _view.y, tall)
	_glass.set_shader_parameter("lens", lens)
	_glass.set_shader_parameter("turn", turn)
	_paint_held(camera, lens)


# The rifle and arms ride on the camera, so they are masked out of the blur.
func _paint_held(camera: Camera3D, lens: Vector2) -> void:
	_frames += 1
	if _held_meshes.is_empty() or _frames % 30 == 0:
		_held_meshes = camera.find_children("*", "MeshInstance3D", true, false)
	var item := _held_shape.get_canvas_item()
	RenderingServer.canvas_item_clear(item)
	for outline: PackedVector2Array in held_outlines(camera, _held_meshes, lens, Vector2(_held.size)):
		RenderingServer.canvas_item_add_polygon(item, outline, PackedColorArray([Color.WHITE]))
	_held.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _synced() else SubViewport.UPDATE_ONCE


# Measured on the integrated AMD GPU: with vsync on, a mask drawn once and then left idle made every
# later frame about 1 ms slower, so it is drawn every frame. With vsync off it was the other way round.
func _synced() -> bool:
	return DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED


## Screen outlines of the bounding boxes of camera-fixed meshes, grown by one pixel. The
## boxes do not change, so their corners are kept and moved in one call: a mask a frame was
## the whole cost of the blur.
static var _boxes := {} # mesh -> [box corners, box]
## Parts that cover less than this many pixels of the mask get a square about their centre:
## one projection instead of eight.
const SMALL_PART := 5.0


static func held_outlines(camera: Camera3D, meshes: Array[Node], lens: Vector2, size: Vector2) -> Array[PackedVector2Array]:
	var outlines: Array[PackedVector2Array] = []
	var inverse := camera.global_transform.affine_inverse()
	var half := size * 0.5
	for node: Node in meshes:
		var mesh := node as MeshInstance3D
		# Top-level pieces, like a dropped magazine, have left the hands.
		if not is_instance_valid(mesh) or not mesh.is_visible_in_tree() or (mesh.get_parent() as Node3D).top_level:
			continue
		var frame := inverse * mesh.global_transform
		if not _boxes.has(mesh):
			var box := mesh.get_aabb()
			var corners := PackedVector3Array()
			for corner: int in 8:
				corners.append(box.get_endpoint(corner))
			_boxes[mesh] = [corners, box]
		var cached: Array = _boxes[mesh]
		var box: AABB = cached[1]
		var centre := frame * box.get_center()
		var scale := lens * maxf(-centre.z, 0.04)
		var reach := Vector2.ONE * (box.size.length() * 0.5) / scale * half
		var points := PackedVector2Array()
		if maxf(reach.x, reach.y) < SMALL_PART:
			var at := Vector2(centre.x, centre.y) / scale
			var square := Vector2(1.0 + at.x, 1.0 - at.y) * half
			points = PackedVector2Array([square - reach, square + Vector2(-reach.x, reach.y),
				square + reach, square + Vector2(reach.x, -reach.y)])
		else:
			var moved: PackedVector3Array = frame * cached[0]
			points.resize(moved.size())
			for i in moved.size():
				var p := moved[i]
				var ndc := Vector2(p.x, p.y) / (lens * maxf(-p.z, 0.04))
				points[i] = Vector2(1.0 + ndc.x, 1.0 - ndc.y) * half
		var hull := Geometry2D.convex_hull(points)
		if hull.size() < 4:
			continue
		for grown: PackedVector2Array in Geometry2D.offset_polygon(hull.slice(0, hull.size() - 1), 1.0):
			outlines.append(grown)
	return outlines


# Frame of an instrument: low in its corner, the row lifting towards the edge.
func _seat(key: StringName) -> Transform2D:
	var corner: int = SEATS[key][0]
	var along: float = SEATS[key][1]
	var x := EDGE.x + along
	var left := maxf(1.0 - along / SPAN, 0.0)
	var point := Vector2(x, _view.y - EDGE.y - RISE * left * left)
	var tilt := atan(2.0 * RISE * left / SPAN)
	if corner > 0:
		point.x = _view.x - x
		tilt = -tilt
	return Transform2D(tilt, point)


func _use_seat(key: StringName) -> void:
	_instruments.draw_set_transform_matrix(_seat(key))


func set_primary(weapon: int) -> void:
	if weapon != Tuning.Weapon.RIFLE and weapon != Tuning.Weapon.SNIPER:
		return
	if _primary == weapon:
		return
	if _weapon == _primary:
		set_weapon(weapon)
	else:
		_primary = weapon
		_weapons.queue_redraw()


func set_weapon(weapon: int) -> void:
	if weapon == _weapon or not Tuning.WEAPONS.has(weapon):
		return
	_weapon = weapon
	if weapon == Tuning.Weapon.RIFLE or weapon == Tuning.Weapon.SNIPER:
		_primary = weapon
	if weapon != Tuning.Weapon.SNIPER:
		set_scoped(false)
	_reloading = false
	_use_reload_clock = false
	_reload_fraction = 0.0
	_reload_elapsed = 0.0
	_sync_weapon_ammo()
	_switch_left = SELECT_TIME
	_position_glint()
	_switch_glint.modulate.a = 1.0
	_switch_glint.show()
	_weapons.queue_redraw()


func set_weapon_ammo(weapon: int, ammo: int) -> void:
	if weapon == Tuning.Weapon.KNIFE or not Tuning.WEAPONS.has(weapon):
		return
	ammo = maxi(0, ammo)
	if ammo == _magazines[weapon]:
		return
	_magazines[weapon] = ammo
	if weapon == _weapon:
		_sync_weapon_ammo()
	if weapon == _weapon or weapon == _primary or weapon == Tuning.Weapon.PISTOL:
		_weapons.queue_redraw()


func _sync_weapon_ammo() -> void:
	_ammo = _magazines[_weapon]
	_ammo_text = str(_ammo).pad_zeros(2) if _weapon != Tuning.Weapon.KNIFE else ""


func _position_glint() -> void:
	var slot := 0 if _weapon == _primary else _weapon - Tuning.Weapon.PISTOL + 1
	_switch_glint.transform = _seat(WEAPON_SEATS[slot])
	_glint_home = _switch_glint.position


func set_scoped(on: bool) -> void:
	_scoped = on
	_marks.visible = not on


# Primary, pistol, knife. The one in hand sits on a steel plate under its ammunition.
func _draw_weapon_strip() -> void:
	for slot: int in 3:
		var weapon: int = _primary if slot == 0 else Tuning.Weapon.PISTOL + slot - 1
		var held := weapon == _weapon
		var full: int = Tuning.WEAPONS[weapon]["magazine"]
		var left := _magazines[weapon]
		var low := full > 0 and left * 4 <= full + 3
		_weapons.draw_set_transform_matrix(_seat(WEAPON_SEATS[slot]))
		if held:
			_weapons.draw_colored_polygon(_slot_plate, PLATE)
			_weapons.draw_polyline(_slot_edge, STEEL, 2.0)
			if full > 0:
				var color := BRASS if _reloading else (RUST if low else BONE)
				_letters(_ammo_text, Vector2(0, -16), 24, color, -1.0, _weapons)
		# The pistol is tall for its length, so it is drawn smaller than the long arms.
		var tall := (50.0 if held else 42.0) * (0.8 if weapon == Tuning.Weapon.PISTOL else 1.0)
		_icon(_weapons, WEAPON_ICONS[weapon], Vector2(0, 9), tall, STEEL if held else _ink(STEEL, 0.55))
		if held and _reloading:
			_weapons.draw_rect(Rect2(-18, 21, 36, 4), INK)
			_weapons.draw_rect(Rect2(-18, 21, roundf(36.0 * _reload_fraction), 4), BRASS)
		elif not held and full > 0:
			# The reserve mark: what is left in a weapon that is put away.
			_weapons.draw_rect(Rect2(-13, 21, 26, 4), INK)
			_weapons.draw_rect(Rect2(-12, 22, ceilf(24.0 * minf(float(left) / full, 1.0)), 2),
				RUST if low else _ink(BONE, 0.7))
	_weapons.draw_set_transform_matrix(Transform2D.IDENTITY)


func set_player_state(s: Dictionary) -> void:
	var rig := int(s.get("rig", _rig))
	var charge_key := "transfer_ready" if rig == Rig.CLIMBER else "fuel"
	var charge := clampf(float(s.get(charge_key, _charge if rig == _rig else 1.0)), 0.0, 1.0)
	if s.has("ammo"):
		set_weapon_ammo(_weapon, int(s["ammo"]))
	var wall_ctx: String = s.get("wall_ctx", "")
	var grip := rig == Rig.CLIMBER and (wall_ctx == "GRAB" or wall_ctx == "TRANSFER")
	var reloading := _weapon != Tuning.Weapon.KNIFE and bool(s.get("reloading", _reloading))
	var ads := bool(s.get("ads", _ads))
	if ads != _ads:
		_ads = ads
		_marks.queue_redraw()
	if rig != _rig or not is_equal_approx(charge, _charge):
		_charge_age = 0.0
	var manual_fraction := reloading and s.has("reload_progress")
	var reload_fraction := _reload_fraction if reloading else 0.0
	if reloading and not _reloading:
		_reload_elapsed = 0.0
	if manual_fraction:
		reload_fraction = clampf(float(s["reload_progress"]), 0.0, 1.0)
	if rig != _rig or charge != _charge or grip != _grip:
		_instruments.queue_redraw()
	if reloading != _reloading or reload_fraction != _reload_fraction:
		_weapons.queue_redraw()
	_rig = rig
	_charge = charge
	_grip = grip
	_reloading = reloading
	_reload_fraction = reload_fraction
	_use_reload_clock = reloading and not manual_fraction


func set_health(hp: int) -> void:
	hp = clampi(hp, 0, FULL_HP)
	# The match reports full health on spawn, when the view jumps.
	if hp == FULL_HP:
		_skip_blur = 2
	if hp != _health:
		_health = hp
		_health_age = 0.0
		_instruments.queue_redraw()


func set_match_state(s: Dictionary, my_slot: int) -> void:
	var phase := str(s.get("phase", "waiting"))
	_my_slot = my_slot if my_slot in [0, 1] else -1
	_practice = bool(s.get("practice", false))
	var scores: Variant = s.get("scores", _scores)
	if scores is Array and scores.size() >= 2:
		_scores = [int(scores[0]), int(scores[1])]
	var votes: Variant = s.get("rematch_votes", [])
	if votes is Array and votes.size() >= 2:
		_rematch_votes = [bool(votes[0]), bool(votes[1])]
	elif _phase != phase:
		_rematch_votes = [false, false]

	_state_icon = &""
	_result_icon = &""
	_clock = ""
	var time_left := float(s.get("time_left", 0.0))
	match phase:
		"waiting":
			if not _practice:
				_state_icon = &"left" if s.get("opponent_left", false) else &"waiting"
		"countdown":
			_state_icon = &"countdown"
			_clock = str(maxi(0, ceili(time_left)))
		"playing":
			if not _practice:
				var present: Variant = s.get("present", [true, true])
				if _my_slot >= 0 and present is Array and present.size() >= 2 and not present[1 - _my_slot]:
					_state_icon = &"left"
				_clock = format_time(time_left) if time_left > 0.0 else ""
				if s.get("sudden_death", false):
					_clock = ""
					if _state_icon.is_empty():
						_state_icon = &"sudden"
		"ended":
			_winner = int(s.get("winner", -1))
			_result_icon = &"flag"
			if _winner in [0, 1] and _my_slot >= 0:
				_result_icon = &"victory" if _winner == _my_slot else &"defeat"
	var rigs: Variant = s.get("rigs", [])
	if _my_slot >= 0 and rigs is Array and rigs.size() >= 2:
		_intro.follow(phase, int(rigs[_my_slot]))
	var mine := maxi(_my_slot, 0)
	_score = "" if _practice else "%d   /   %d" % [_scores[mine], _scores[1 - mine]]
	_phase = phase
	_update_actions()
	_backing.queue_redraw()
	_instruments.queue_redraw()
	_marks.queue_redraw()


func show_banner(text: String, seconds: float) -> void:
	_banner_seconds = maxf(seconds, 0.0)
	_banner_icon = Icons.banner_icon(text)
	_fallback = text if _banner_icon.is_empty() else ""
	_instruments.queue_redraw()


# ui/hit_feedback draws the hit marker and damage arcs; these only satisfy DuelHud's interface.
func flash_hit(_killed: bool) -> void:
	pass


func show_damage_from(_angle_rad: float) -> void:
	pass


func _on_rematch_pressed() -> void:
	if _my_slot >= 0:
		_rematch_votes[_my_slot] = true
	_update_actions()
	_instruments.queue_redraw()
	rematch_pressed.emit()


func _update_actions() -> void:
	if _rematch_action == null:
		return
	var center := _view.x * 0.5
	_rematch_action.position = Vector2(center - 65, 149)
	_leave_action.position = Vector2(center + 9 if not _practice else center - 28, 149)
	_rematch_action.visible = _phase == "ended" and not _practice
	_leave_action.visible = _phase == "ended"
	_rematch_action.disabled = _my_slot < 0 or _rematch_votes[_my_slot]


func _process(delta: float) -> void:
	var motion := false
	if _health_age < FADE_DELAY + 0.6:
		_health_age += delta
		motion = _health == FULL_HP and _health_age >= FADE_DELAY
	if _charge_age < FADE_DELAY + 0.6:
		_charge_age += delta
		motion = motion or (_charge >= 1.0 and _charge_age >= FADE_DELAY)
	if _use_reload_clock and _reload_fraction < 1.0:
		_reload_elapsed += delta
		_reload_fraction = clampf(_reload_elapsed / float(Tuning.WEAPONS[_weapon]["reload"]), 0.0, 1.0)
		_weapons.queue_redraw()
	if _switch_left > 0.0:
		_switch_left = maxf(0.0, _switch_left - delta)
		_switch_glint.modulate.a = minf(_switch_left / 0.09, 1.0)
		_switch_glint.visible = _switch_left > 0.0
		# The latch drops onto the plate and stops dead.
		var drop := maxf(_switch_left / SELECT_TIME - 0.5, 0.0) * 2.0
		_switch_glint.position = _glint_home + Vector2(0, -7.0 * drop)
	if _banner_seconds > 0.0:
		_banner_seconds -= delta
		motion = motion or _banner_seconds <= 0.0
	if motion:
		_instruments.queue_redraw()


func _rest(age: float) -> float:
	return lerpf(1.0, REST_ALPHA, smoothstep(FADE_DELAY, FADE_DELAY + 0.6, age))


func _ink(color: Color, opacity: float) -> Color:
	return Color(color, color.a * opacity)


func _icon(surface: Control, key: StringName, origin: Vector2, height: float, color: Color) -> void:
	# A dark keyline holds the icon against a bright wall.
	for step: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		Icons.paint(surface, key, origin + step, height, Color(INK, INK.a * color.a * 0.8))
	Icons.paint(surface, key, origin, height, color)


func _letters(value: String, center: Vector2, height: int, color: Color, width: float = -1.0, surface: Control = _instruments) -> void:
	var measured := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, height)
	var span := minf(measured.x, width) if width > 0.0 else measured.x
	var origin := Vector2(roundf(center.x - span * 0.5), roundf(center.y + _font.get_ascent(height) - measured.y * 0.5))
	surface.draw_string_outline(_font, origin, value, HORIZONTAL_ALIGNMENT_LEFT, width, height, 5, INK)
	surface.draw_string(_font, origin, value, HORIZONTAL_ALIGNMENT_LEFT, width, height, color)


func _polygon(surface: Control, origin: Vector2, outline: PackedVector2Array, color: Color, stroke: Color) -> void:
	for index: int in outline.size():
		outline[index] += origin
	surface.draw_colored_polygon(outline, color)
	outline.append(outline[0])
	surface.draw_polyline(outline, stroke, 1.0, true)


func _draw_backing() -> void:
	var c := _view.x * 0.5
	if _phase == "ended":
		_polygon(_backing, Vector2(c, 0), PackedVector2Array([
			Vector2(-72, 82), Vector2(-61, 73), Vector2(61, 73), Vector2(72, 82),
			Vector2(72, 184), Vector2(62, 194), Vector2(-62, 194), Vector2(-72, 184)]), PLATE, HAIRLINE)


func _draw_instruments() -> void:
	var x := _view.x
	var center := x * 0.5
	var health_color := BONE.lerp(RUST, 1.0 - float(_health) / FULL_HP)
	var health_alpha := _rest(_health_age) if _health == FULL_HP else 1.0
	var charge_alpha := _rest(_charge_age) if _charge >= 1.0 else 1.0
	var charge_color := _ink(BRASS if _charge < 0.3 else BONE, charge_alpha)
	_use_seat(&"charge")
	_instruments.draw_arc(Vector2.ZERO, 16, -2.38, 1.08, 24, _ink(INK, charge_alpha), 5.0, true)
	_instruments.draw_arc(Vector2.ZERO, 16, -2.38, 1.08, 24, _ink(HAIRLINE, charge_alpha), 3.0, true)
	if _charge > 0.0:
		_instruments.draw_arc(Vector2.ZERO, 16, -2.38, -2.38 + 3.46 * _charge, 24, charge_color, 2.2, true)
	_icon(_instruments, &"climber" if _rig == Rig.CLIMBER else &"jetpack", Vector2.ZERO, 17, charge_color)
	if _rig == Rig.CLIMBER:
		_use_seat(&"grip")
		_icon(_instruments, &"grip", Vector2.ZERO, 15, BRASS if _grip else _ink(BONE, 0.36))
	_use_seat(&"health")
	_icon(_instruments, &"health", Vector2.ZERO, 16, _ink(health_color, health_alpha))
	# Six angular segments of 25: a rifle body hit visibly takes half of one.
	for index: int in 6:
		_use_seat(HEALTH_SEATS[index])
		var fill := clampf(_health / 25.0 - index, 0.0, 1.0)
		_instruments.draw_colored_polygon(_health_track, _ink(INK, health_alpha))
		if fill > 0.0:
			_instruments.draw_rect(Rect2(-5, -4, roundf(10.0 * fill), 9), _ink(health_color, health_alpha))
		_instruments.draw_line(Vector2(-3, -5.5), Vector2(6, -5.5), _ink(STEEL, 0.55 * health_alpha), 1.0)
	_instruments.draw_set_transform_matrix(Transform2D.IDENTITY)

	if not _score.is_empty():
		_letters(_score, Vector2(center, 41), 22, BONE)
	if not _clock.is_empty() or not _state_icon.is_empty():
		var status := _state_icon if not _state_icon.is_empty() else &"clock"
		var status_position := Vector2(center, 80 if not _score.is_empty() else 42)
		var status_color := BRASS if status in [&"left", &"sudden", &"countdown"] else BONE
		_icon(_instruments, status, status_position + Vector2(-23 if not _clock.is_empty() else 0, 0), 17, status_color)
		if not _clock.is_empty():
			_letters(_clock, status_position + Vector2(9, 0), 17, status_color)
	if _phase == "ended":
		var result_color := RUST if _result_icon == &"defeat" else BRASS
		_icon(_instruments, _result_icon, Vector2(center, 109), 38, result_color)
		_draw_action(_rematch_action, &"rematch")
		_draw_action(_leave_action, &"leave")
		if _rematch_action.visible:
			for index: int in 2:
				var p := _rematch_action.get_rect().get_center() + Vector2(-5 + index * 10, 13)
				var slot := 1 - _my_slot if index == 1 else _my_slot
				_instruments.draw_circle(p, 2, BRASS if _my_slot >= 0 and _rematch_votes[slot] else HAIRLINE)
	elif _banner_seconds > 0.0:
		var banner_pos := Vector2(center, 119)
		if _banner_icon == &"rigs":
			# Each rig over the key that picks it in Practice.
			_icon(_instruments, &"jetpack", banner_pos + Vector2(-20, 0), 21, BONE)
			_icon(_instruments, &"climber", banner_pos + Vector2(20, 0), 21, BONE)
			_icon(_instruments, &"f1", banner_pos + Vector2(-20, 23), 21, BRASS)
			_icon(_instruments, &"f2", banner_pos + Vector2(20, 23), 21, BRASS)
		elif not _banner_icon.is_empty():
			_icon(_instruments, _banner_icon, banner_pos, 23, BRASS)
		else:
			_letters(_fallback, banner_pos, 14, BONE, 500)


func _draw_action(button: Button, key: StringName) -> void:
	if not button.visible:
		return
	var bounds := button.get_rect()
	var highlighted := button.is_hovered() or button.has_focus()
	var color := BRASS if highlighted else BONE
	if button.disabled:
		color = _ink(color, 0.43)
	_instruments.draw_rect(bounds, INK if highlighted else PLATE)
	_instruments.draw_rect(bounds, color if highlighted else HAIRLINE, false, 1.0)
	_icon(_instruments, key, bounds.get_center() + Vector2(0, -2 if key == &"rematch" else 0), 20, color)


func set_spread(share: float) -> void:
	var gap := maxf(4.0, roundf(share * _view.y * 0.5))
	if gap != _spread_gap:
		_spread_gap = gap
		_marks.queue_redraw()


func _draw_marks() -> void:
	if _phase == "ended":
		return
	var center := (_view * 0.5).round()
	if not _ads:
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			_marks.draw_line(center + direction * _spread_gap, center + direction * (_spread_gap + 4), INK, 3.0)
			_marks.draw_line(center + direction * _spread_gap, center + direction * (_spread_gap + 4), BONE, 1.0)
