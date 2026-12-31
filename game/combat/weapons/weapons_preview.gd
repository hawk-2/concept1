extends Node3D
## A deterministic range and studio for the combat views and body meshes.
## godot --path game res://combat/weapons/weapons_preview.tscn

const Carbine = preload("res://combat/carbine.gd")
const CameraMotion = preload("res://player/camera_motion.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const Command = preload("res://player/player_command.gd")
const Colors = preload("res://player/body/colors.gd")
const Tuning = preload("res://core/tuning.gd")
const Weapon = Tuning.Weapon
const Body = preload("res://player/body/cyborg.gd")
const STEP := 1.0 / 120.0

class Shooter extends CharacterBody3D:
	signal fire_requested(origin: Vector3, direction: Vector3)
	signal reload_started
	enum Rig { JETPACK, CLIMBER }
	enum Mode { GROUND, AIR, FLY, WALL, TRANSFER }
	var rig := Rig.CLIMBER
	var mode := Mode.GROUND
	var yaw: float
	var pitch: float
	var head: Node3D = self
	enum ArmPhase { NONE, REACH, BITE, PULL, SETTLE }
	var arm_phase: int
	var pull_count: int
	var palette: int
	var camera := CameraMotion.new()
	var carbine := Carbine.new()

	func _ready() -> void:
		add_child(camera)
		camera.current = true
		camera.add_child(carbine)

	func _apply_look() -> void:
		rotation = Vector3(pitch, yaw, 0.0)

	func add_recoil(_amount: Vector2) -> void:
		pass

	func get_shot_origin() -> Vector3:
		return camera.global_position

	func get_aim_direction() -> Vector3:
		return -camera.global_basis.z

	func view_look() -> Vector2:
		return Vector2(yaw, pitch)

	func color_slot() -> int:
		return palette


var _stage := Node3D.new()
var _range := Node3D.new()
var _studio := Node3D.new()
var _studio_camera := Camera3D.new()
var _shooter := Shooter.new()
var _effects := ShotEffects.new()
var _backdrop: Environment
var _path: String
var _failed: bool


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_window().title = "Weapon Preview"
	get_window().size = Vector2i(960, 540)
	_path = ProjectSettings.globalize_path("res://../../../shots/night").simplify_path()
	if not DirAccess.dir_exists_absolute(_path):
		push_error("Preview directory is missing: " + _path)
		get_tree().quit(1)
		return
	seed(73)
	add_child(_stage)
	_stage.add_child(_range)
	_stage.add_child(_studio)
	_stage.add_child(_studio_camera)
	_light(-38, -32, Color(1.0, 0.91, 0.78), 1.22)
	_light(-53, 137, Color(0.66, 0.82, 1.0), 0.78)
	var ambient := WorldEnvironment.new()
	_backdrop = Environment.new()
	ambient.environment = _backdrop
	ambient.environment.background_mode = Environment.BG_COLOR
	ambient.environment.background_color = Color(0.23, 0.25, 0.28)
	ambient.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.environment.ambient_light_color = Color(0.64, 0.68, 0.75)
	ambient.environment.ambient_light_energy = 0.58
	_stage.add_child(ambient)
	_make_range()
	_stage.add_child(_effects)
	_range.add_child(_shooter)
	_shooter.position.y = 1.58
	_shooter.carbine.effects = _effects
	# -- sniper <tag>: only the pictures of that piece of work. The knife is drawn by soft_shots.gd.
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "sniper":
		await _sniper_shots(args[1])
		get_tree().quit(1 if _failed else 0)
		return
	for kind: int in Tuning.WEAPONS:
		if kind != Weapon.KNIFE_HEAVY:
			await _first_person(kind)
	_range.hide()
	_effects.clear()
	await _lineup()
	await _third_person()
	get_tree().quit(1 if _failed else 0)


func _first_person(kind: int) -> void:
	var label: String = Tuning.WEAPONS[kind].name
	var carbine := _shooter.carbine
	_shooter.palette = kind % 2
	var select := Command.new()
	select.primary = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
	select.weapon = 1 if kind == Weapon.PISTOL else (2 if kind == Weapon.KNIFE else 0)
	# Begin each switch with a different weapon already drawn.
	var start := Command.new()
	start.weapon = 1 if kind == Weapon.RIFLE else 0
	_tick(start)
	_advance(float(Tuning.WEAPONS[carbine.weapon].draw) + 0.22, start)
	_tick(select)
	_advance(float(Tuning.WEAPONS[kind].draw) * 0.76, select)
	await _capture("combat_%s_switch.png" % label)
	_advance(0.66, select)
	await _capture("combat_%s_rest.png" % label)
	if kind == Weapon.SNIPER:
		select.ads = true
		_advance(0.45, select)
		await _capture("combat_sniper_scope.png")
		select.ads = false
		_advance(0.37, select)
	select.fire = true
	_tick(select)
	select.fire = false
	_advance(Tuning.KNIFE_HIT_DELAY if kind == Weapon.KNIFE else STEP, select)
	await _capture("combat_%s_fire.png" % label)
	if kind == Weapon.SNIPER:
		_advance(float(Tuning.WEAPONS[kind].interval) * Carbine.BOLT_EJECT_PHASE, select)
		await _capture("combat_sniper_bolt.png")
	_advance(float(Tuning.WEAPONS[kind].interval), select)
	if kind == Weapon.KNIFE:
		select.fire = true
		_tick(select)
		select.fire = false
		_advance(Tuning.KNIFE_HIT_DELAY, select)
		await _capture("combat_knife_reverse.png")
	else:
		select.reload_pressed = true
		_tick(select)
		select.reload_pressed = false
		var duration: float = Tuning.WEAPONS[kind].reload
		_advance(duration * (0.34 if kind == Weapon.RIFLE else 0.52), select)
		await _capture("combat_%s_reload.png" % label)
		_advance(duration, select)
	_effects.clear()


func _sniper_shots(tag: String) -> void:
	var select := Command.new()
	select.primary = Weapon.SNIPER
	_advance(1.2, select)
	await _capture("combat_sniper2_rest_%s.png" % tag)
	await _coverage()
	select.ads = true
	_advance(0.5, select)
	await _capture("combat_sniper2_scoped_%s.png" % tag)
	select.ads = false
	_advance(0.4, select)
	select.fire = true
	_tick(select)
	select.fire = false
	_advance(float(Tuning.WEAPONS[Weapon.SNIPER].interval) * Carbine.BOLT_EJECT_PHASE, select)
	await _capture("combat_sniper2_bolt_%s.png" % tag)
	_advance(float(Tuning.WEAPONS[Weapon.SNIPER].interval), select)
	select.reload_pressed = true
	_tick(select)
	select.reload_pressed = false
	_advance(float(Tuning.WEAPONS[Weapon.SNIPER].reload) * 0.30, select)
	await _capture("combat_sniper2_reload_%s.png" % tag)
	_range.hide()
	_effects.clear()
	_studio_camera.current = true
	_studio_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_backdrop.background_color = Color(0.56, 0.57, 0.59)
	await _body_holding(tag)
	await _side_by_side(tag)


# Share of the screen the weapon itself hides at the hip, without the arms.
func _coverage() -> void:
	var view := _shooter.carbine.view
	_range.remove_child(_shooter)
	_stage.add_child(_shooter)
	_range.hide()
	var rifle := Command.new()
	for command: Command in [_held(Weapon.SNIPER), rifle]:
		_advance(1.2, command)
		view._right.shown.hide()
		view._left.shown.hide()
		var image := await _grab_frame()
		var clear := image.get_pixel(0, 0)
		var covered := 0
		var centre := 0
		for y in image.get_height():
			for x in image.get_width():
				if not image.get_pixel(x, y).is_equal_approx(clear):
					covered += 1
					# The middle third, where the target is.
					if absi(x * 2 - image.get_width()) * 3 < image.get_width() and absi(y * 2 - image.get_height()) * 3 < image.get_height():
						centre += 1
		var total := image.get_width() * image.get_height()
		print("Hip cover %s: %.2f%% of the screen, %.2f%% of the middle third" % [
			Tuning.WEAPONS[_shooter.carbine.weapon].name, 100.0 * covered / total, 900.0 * centre / total])
		view._right.shown.show()
		view._left.shown.show()
	_stage.remove_child(_shooter)
	_range.add_child(_shooter)
	_range.show()
	_advance(1.2, _held(Weapon.SNIPER))


func _held(primary: int) -> Command:
	var command := Command.new()
	command.primary = primary
	return command


# The sniper in the hands of a body, three quarters from the front.
func _body_holding(tag: String) -> void:
	var body := Body.create(_studio, 0, 0, false) as Body
	var motion := Body.Motion.new()
	motion.weapon = Weapon.SNIPER
	for _i in 120:
		body.pose(motion, 1.0 / 60.0)
	_studio_camera.size = 1.75
	_studio_camera.position = Vector3(2.4, 1.35, -2.0)
	_studio_camera.look_at(Vector3(0.0, 1.15, -0.25))
	await _capture("combat_sniper2_third_%s.png" % tag)
	body.queue_free()
	await get_tree().process_frame


# Side on, the rifle above the sniper, both from the same trigger grip so the lengths compare.
func _side_by_side(tag: String) -> void:
	_studio_camera.position = Vector3(0.0, 0.0, 3.0)
	_studio_camera.look_at(Vector3.ZERO)
	_studio_camera.size = 0.93
	for i in 2:
		var model: PackedScene = RifleView.MODEL if i == 0 else RifleView.AlternateView.MODELS[Weapon.SNIPER]
		var light: Texture2D = RifleView.RIFLE_LIGHT if i == 0 else RifleView.AlternateView.LIGHTS[Weapon.SNIPER]
		var node := model.instantiate() as Node3D
		_studio.add_child(node)
		var look := RifleView._look(light, 1.0)
		Colors.paint(look, 0)
		var triangles := 0
		var draws := 0
		for piece: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			piece.material_override = look
			triangles += piece.mesh.surface_get_array_index_len(0) / 3
			draws += piece.mesh.get_surface_count()
		print("Model ", i, ": ", triangles, " triangles, ", draws, " draws")
		node.basis = Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT)
		node.position = Vector3(-0.20, 0.17 if i == 0 else -0.16, 0.0)
	var held := load("res://combat/weapons/sniper_body.res") as ArrayMesh
	print("Body mesh: ", held.surface_get_array_index_len(0) / 3, " triangles")
	await _capture("combat_sniper2_lineup_%s.png" % tag)


func _grab_frame() -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _tick(command: Command) -> void:
	_shooter.carbine.step(_shooter, command, STEP)
	_shooter.camera.update(_shooter, STEP)
	_shooter.carbine.view.update(_shooter, STEP)
	_shooter.carbine.show_muzzle()
	_effects.set_process(false)
	_effects._process(STEP)


func _advance(time: float, command: Command) -> void:
	for _frame in roundi(time / STEP):
		_tick(command)


func _lineup() -> void:
	_studio_camera.current = true
	_studio_camera.position = Vector3(0.0, 0.08, 3.0)
	_studio_camera.look_at(Vector3(0.0, 0.08, 0.0))
	_studio_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_studio_camera.size = 1.40
	_backdrop.background_color = Color(0.56, 0.57, 0.59)
	# Side on, muzzle to the right, stacked by size.
	var display_basis := Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT)
	var heights: Array[float] = [0.57, 0.22, -0.11, -0.39]
	for kind: int in RifleView.AlternateView.MODELS.keys() + [Weapon.RIFLE]:
		var model: PackedScene = RifleView.MODEL if kind == Weapon.RIFLE else RifleView.AlternateView.MODELS[kind]
		var light: Texture2D = RifleView.RIFLE_LIGHT if kind == Weapon.RIFLE else RifleView.AlternateView.LIGHTS[kind]
		var node := model.instantiate() as Node3D
		_studio.add_child(node)
		var look := RifleView._look(light, 1.0)
		Colors.paint(look, 0)
		var bounds := AABB()
		for piece: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			piece.material_override = look
			var box := piece.transform * piece.get_aabb()
			bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
		node.basis = Basis(Vector3.UP, -0.22) * display_basis
		node.position = Vector3(0.0, heights[kind], 0.0) - node.basis * bounds.get_center()
	await _capture("combat_weapons_lineup.png")
	_backdrop.background_color = Color(0.23, 0.25, 0.28)
	for model: Node in _studio.get_children():
		model.queue_free()
	await get_tree().process_frame


func _third_person() -> void:
	var display_basis := Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT)
	var span: Array[float] = [0.98, 1.29, 0.35, 0.38]
	for kind: int in RifleView.AlternateView.MODELS.keys() + [Weapon.RIFLE]:
		var label: String = Tuning.WEAPONS[kind].name
		var piece := MeshInstance3D.new()
		piece.mesh = load("res://combat/weapons/%s_body.res" % label)
		var look := RifleView._look(load("res://combat/weapons/%s_body_light.png" % label), 1.0)
		Colors.paint(look, kind % 2)
		piece.material_override = look
		_studio.add_child(piece)
		piece.basis = Basis(Vector3.UP, -0.18) * Basis(Vector3.RIGHT, 0.11) * display_basis
		piece.position = -(piece.basis * piece.mesh.get_aabb().get_center())
		_studio_camera.position = Vector3(0.0, 0.0, 3.0)
		_studio_camera.look_at(Vector3.ZERO)
		_studio_camera.size = span[kind] * 0.84
		print("Body mesh ", label, ": ", piece.mesh.surface_get_array_index_len(0) / 3, " triangles")
		await _capture("combat_%s_third_person.png" % label)
		piece.queue_free()
		await get_tree().process_frame


func _light(pitch: float, yaw: float, color: Color, power: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(pitch, yaw, 0.0)
	light.light_color = color
	light.light_energy = power
	_stage.add_child(light)


func _make_range() -> void:
	_block(Vector3(0, -0.11, -5), Vector3(15, .20, 22), Color(0.22, 0.23, 0.25))
	_block(Vector3(0, 2.0, -9), Vector3(14, 4, .20), Color(0.24, 0.27, 0.30))
	for x: float in [-4.4, -2.2, 2.2, 4.4]:
		_block(Vector3(x, 1.98, -8.84), Vector3(.39, 4.0, .26), Color(0.13, 0.15, 0.17))
	for y: float in [0.34, 2.96, 3.24]:
		_block(Vector3(0.0, y, -8.76), Vector3(14.0, .044, .10), Color(0.36, 0.35, 0.33))
	for x: float in [-1.42, 0.0, 1.42]:
		_block(Vector3(x, 0.74, -6.60), Vector3(.077, 1.48, .12), Color(0.10, 0.13, 0.15))
		_block(Vector3(x, 1.58, -6.56), Vector3(.50, .69, .084), Color(0.14, 0.17, 0.19))
		_block(Vector3(x, 1.58, -6.50), Vector3(.39, .39, .040), Color(0.72, 0.77, 0.75))
		_block(Vector3(x, 1.58, -6.47), Vector3(.23, .23, .025), Color(0.09, 0.14, 0.16))
		_block(Vector3(x, 1.58, -6.45), Vector3(.10, .10, .012), Color(0.63, 0.29, 0.13))


func _block(at: Vector3, size: Vector3, color: Color) -> void:
	var model := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.76
	mesh.material = material
	model.mesh = mesh
	model.position = at
	_range.add_child(model)


func _capture(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := _path.path_join(label)
	var result := get_viewport().get_texture().get_image().save_png(path)
	if result != OK:
		_failed = true
		push_error("Could not save %s (%d)" % [path, result])
	else:
		print("Saved ", path)
