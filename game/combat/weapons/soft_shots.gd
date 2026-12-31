extends Node3D
## First-person pictures and hip cover without a window: the posed meshes are drawn by a small software rasteriser.
## godot --headless --path game res://combat/weapons/soft_shots.tscn -- cover | knife | weapons <tag> | idle <file.png> | draw | draw_rifle

const Command = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const Colors = preload("res://player/body/colors.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const Weapon = Tuning.Weapon
const STEP := 1.0 / 120.0
const NAMES := {Weapon.RIFLE: "rifle", Weapon.SNIPER: "sniper", Weapon.PISTOL: "pistol", Weapon.KNIFE: "knife"}

@onready var _player = $Player
var _view: RifleView
var _size := Vector2i(640, 360)
var _color: PackedColorArray
var _depth: PackedFloat32Array
var _path: String


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_player.set_process(false)
	_view = _player.carbine.view
	_path = ProjectSettings.globalize_path("res://../../../shots/night").simplify_path()
	_player.respawn(Transform3D.IDENTITY, 0)
	var args := OS.get_cmdline_user_args()
	match args[0] if args.size() > 0 else "cover":
		"cover": _cover()
		"knife": _knife()
		"weapons": _weapons(args[1])
		"idle": _idle(args[1])
		"draw": _draws()
		"draw_rifle": _rifle_draw()
	get_tree().quit()


# One large smoothed frame of the knife at rest.
func _idle(label: String) -> void:
	_size = Vector2i(1920, 1080)
	_hold(Weapon.KNIFE)
	var frame := _frame()
	frame.resize(960, 540, Image.INTERPOLATE_LANCZOS)
	var file := _path.path_join(label)
	print("Saved " if frame.save_png(file) == OK else "Could not save ", file)


func _tick(command: Command) -> void:
	_player.carbine.step(_player, command, STEP)
	_player.camera.update(_player, STEP)
	_view.update(_player, STEP)


func _advance(time: float, command: Command) -> void:
	for _i in roundi(time / STEP):
		_tick(command)


func _hold(kind: int) -> Command:
	var command := Command.new()
	command.primary = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
	command.weapon = 1 if kind == Weapon.PISTOL else (2 if kind == Weapon.KNIFE else 0)
	_advance(1.6, command)
	return command


# Share of the screen hidden at the hip, with and without the arms, and of the middle third.
func _cover() -> void:
	_size = Vector2i(640, 360)
	for body in 2:
		_player.respawn(Transform3D.IDENTITY, body)
		for kind: int in NAMES:
			_hold(kind)
			var line := "Hip cover body %d %-6s:" % [body, NAMES[kind]]
			for arms: bool in [true, false]:
				_draw(arms, false)
				var all := 0
				var middle := 0
				for y in _size.y:
					for x in _size.x:
						if _depth[y * _size.x + x] > 0.0:
							all += 1
							if absi(x * 2 - _size.x) * 3 < _size.x and absi(y * 2 - _size.y) * 3 < _size.y:
								middle += 1
				line += "  %s %.2f%% (middle %.2f%%)" % ["with arms" if arms else "weapon only", 100.0 * all / (_size.x * _size.y), 900.0 * middle / (_size.x * _size.y)]
			print(line)


func _knife() -> void:
	var idle := _hold(Weapon.KNIFE)
	var rest := _frame()
	# Eight frames of each attack, from the first tick to the way back; a landed blade is not pictured.
	var sets := [["slash", 0, false, [STEP, 0.05, 0.09, 0.12, 0.15, 0.21, 0.36, 0.50]],
		["backhand", 1, false, [STEP, 0.05, 0.09, 0.12, 0.15, 0.21, 0.36, 0.50]],
		["stab", 0, true, [STEP, 0.10, 0.20, 0.26, 0.30, 0.42, 0.72, 0.92]]]
	for entry: Array in sets:
		_advance(1.6, idle)
		for _i in int(entry[1]):
			_press(idle, false)
			_advance(Tuning.WEAPONS[Weapon.KNIFE].interval, idle)
		_press(idle, entry[2])
		var frames: Array[Image] = []
		var ticks := 1
		for when: float in entry[3]:
			while ticks < roundi(when / STEP):
				_tick(idle)
				ticks += 1
			frames.append(_frame())
		_strip(frames, "combat_knife5_%s_strip.png" % entry[0], 4)
	_hold(Weapon.RIFLE)
	_tick(idle)
	var drawn: Array[Image] = []
	var since := STEP
	for when: float in [0.117, 0.15, 0.18, 0.21, 0.25]:
		_advance(when - since, idle)
		since = roundi(when / STEP) * STEP
		drawn.append(_frame())
	drawn.append(rest)
	_strip(drawn, "combat_knife5_draw.png")


# Five moments of every draw, from the weapon appearing to the finished weapon.
func _draws() -> void:
	for kind: int in NAMES:
		var other := Weapon.PISTOL if kind != Weapon.PISTOL else Weapon.RIFLE
		_hold(other)
		var command := Command.new()
		command.primary = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
		command.weapon = 1 if kind == Weapon.PISTOL else (2 if kind == Weapon.KNIFE else 0)
		var draw: float = Tuning.WEAPONS[kind].draw
		var frames: Array[Image] = []
		var since := 0.0
		for share: float in [0.50, 0.58, 0.66, 0.74, 0.84, 1.05]:
			var ticks := roundi((share * draw - since) / STEP)
			for _i in ticks:
				_tick(command)
			since += ticks * STEP
			frames.append(_frame())
		_strip(frames, "combat_draw_%s_strip.png" % NAMES[kind])


# The beats of the rifle's draw, seconds after it is asked for; the last frame is at rest.
func _rifle_draw() -> void:
	_hold(Weapon.PISTOL)
	var command := Command.new()
	command.weapon = 0
	var frames: Array[Image] = []
	var ticks := 0
	for when: float in [0.29, 0.34, 0.41, 0.48, 0.54, 0.59, 0.65, 0.75]:
		while ticks < roundi(when / STEP):
			_tick(command)
			ticks += 1
		frames.append(_frame())
	_strip(frames, "combat_draw_rifle2_strip.png", 4)


func _press(command: Command, heavy: bool) -> void:
	command.fire = not heavy
	command.ads = heavy
	_tick(command)
	command.fire = false
	command.ads = false


func _weapons(tag: String) -> void:
	var frames: Array[Image] = []
	for kind: int in NAMES:
		_hold(kind)
		frames.append(_frame())
	var aim := _hold(Weapon.SNIPER)
	aim.ads = true
	_advance(0.6, aim)
	frames.append(_frame())
	var rifle := _hold(Weapon.RIFLE)
	rifle.ads = true
	_advance(0.6, rifle)
	frames.append(_frame())
	_strip(frames, "combat_weapons_%s.png" % tag)


func _strip(frames: Array[Image], label: String, across := 3) -> void:
	var cell := _size
	var strip := Image.create_empty(cell.x * across, cell.y * 2, false, Image.FORMAT_RGB8)
	for i in frames.size():
		strip.blit_rect(frames[i], Rect2i(0, 0, cell.x - 3, cell.y - 3), Vector2i((i % across) * cell.x, (i / across) * cell.y))
	var error := strip.save_png(_path.path_join(label))
	print("Saved " if error == OK else "Could not save ", _path.path_join(label))


func _frame() -> Image:
	_draw(true, true)
	var image := Image.create_empty(_size.x, _size.y, false, Image.FORMAT_RGB8)
	for y in _size.y:
		for x in _size.x:
			image.set_pixel(x, y, _color[y * _size.x + x].linear_to_srgb())
	# The crosshair.
	for i in range(-7, 8):
		if absi(i) > 2:
			image.set_pixel(_size.x / 2 + i, _size.y / 2, Color.GREEN)
			image.set_pixel(_size.x / 2, _size.y / 2 + i, Color.GREEN)
	return image


func _draw(arms: bool, backdrop: bool) -> void:
	_color.resize(_size.x * _size.y)
	_depth.resize(_size.x * _size.y)
	_depth.fill(0.0)
	if backdrop:
		for y in _size.y:
			var shade := Color(0.16, 0.19, 0.23) if y < _size.y / 2 else Color(0.09, 0.09, 0.10)
			for x in _size.x:
				_color[y * _size.x + x] = shade
	var camera: Camera3D = _player.camera
	var to_eye := camera.global_transform.affine_inverse()
	var focal := _size.y * 0.5 / tan(deg_to_rad(camera.fov * 0.5))
	var paint: Dictionary = Colors.SETS[_player.color_slot()]
	for part: MeshInstance3D in _view.find_children("*", "MeshInstance3D", true, false):
		if not part.is_visible_in_tree() or not part.mesh is ArrayMesh or part == _view._blade_trail or part.top_level:
			continue
		var arm := part.get_parent() is Skeleton3D
		if arm and not arms:
			continue
		var arrays := part.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var placed := PackedVector3Array()
		placed.resize(points.size())
		if arm:
			var skeleton := part.get_parent() as Skeleton3D
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var poses: Array[Transform3D] = []
			for bone in skeleton.get_bone_count():
				poses.append(to_eye * skeleton.global_transform * skeleton.get_bone_global_pose(bone))
			for i in points.size():
				placed[i] = poses[bones[i * 4]] * points[i]
		else:
			var pose := to_eye * part.global_transform
			var look := part.material_override as ShaderMaterial
			# What view.gdshader does to a weapon being drawn.
			var rows := PackedVector4Array()
			if look != null and look.get_shader_parameter(&"assembling") == true:
				rows = look.get_shader_parameter(&"pieces")
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if not rows.is_empty() else PackedColorArray()
			for i in points.size():
				var at := points[i]
				if not rows.is_empty():
					var row := int((1.0 - colors[i].a) * 32.0 + 0.5) * 3
					var v := Vector4(at.x, at.y, at.z, 1.0)
					at = Vector3(rows[row].dot(v), rows[row + 1].dot(v), rows[row + 2].dot(v))
				placed[i] = pose * at
		var codes: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var a := placed[indices[i]]
			var b := placed[indices[i + 1]]
			var c := placed[indices[i + 2]]
			var normal := (c - a).cross(b - a).normalized()
			var light := 0.35 + 0.85 * maxf(0.0, normal.dot(Vector3(-0.35, 0.75, 0.55).normalized()))
			var shade := _shade(codes[indices[i]], paint)
			if codes[indices[i]].r > 0.5 and not arm:
				var energy: Variant = (part.material_override as ShaderMaterial).get_shader_parameter(&"glow_energy")
				if energy != null and float(energy) > 2.6:
					shade = shade.lerp(Color(1.0, 0.85, 0.7), clampf((float(energy) - 2.6) / 6.0, 0.0, 0.8))
			_triangle(a, b, c, shade * light, focal, 1.0)
	if backdrop and _view._blade_trail.visible:
		var trail: MeshInstance3D = _view._blade_trail
		var arrays := trail.mesh.surface_get_arrays(0)
		var pose := to_eye * trail.global_transform
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var head: float = _view._blade_look.get_shader_parameter(&"head")
		for i in range(0, indices.size(), 3):
			if uv[indices[i]].x <= head:
				_triangle(pose * points[indices[i]], pose * points[indices[i + 1]], pose * points[indices[i + 2]],
					Color(0.8, 0.85, 0.9), focal, 0.3)


func _shade(code: Color, paint: Dictionary) -> Color:
	if code.r > 0.5:
		return paint.glow_color * 2.0
	var names := ["line_color", "mech_color", "steel_color", "accent_color", "plate_color", "armor_color"]
	var base: Color = paint[names[clampi(roundi(code.g * 5.0), 0, 5)]]
	# Lifted a little, so dark paint reads in a flat render.
	return base.lerp(paint.edge_color, code.b * 0.5) + Color(0.035, 0.035, 0.04)


func _triangle(a: Vector3, b: Vector3, c: Vector3, color: Color, focal: float, alpha: float) -> void:
	# Anything this close to the eye is behind the near plane.
	if a.z > -0.03 or b.z > -0.03 or c.z > -0.03:
		return
	var half := Vector2(_size) * 0.5
	var p := half + Vector2(a.x, -a.y) * (focal / -a.z)
	var q := half + Vector2(b.x, -b.y) * (focal / -b.z)
	var r := half + Vector2(c.x, -c.y) * (focal / -c.z)
	var area := (q - p).cross(r - p)
	if absf(area) < 0.000001:
		return
	var low := p.min(q).min(r).max(Vector2.ZERO)
	var high := p.max(q).max(r).min(Vector2(_size) - Vector2.ONE)
	for y in range(int(low.y), int(high.y) + 1):
		for x in range(int(low.x), int(high.x) + 1):
			var at := Vector2(x + 0.5, y + 0.5)
			var u := (q - at).cross(r - at) / area
			var v := (r - at).cross(p - at) / area
			var w := 1.0 - u - v
			if u < 0.0 or v < 0.0 or w < 0.0:
				continue
			var near := u / -a.z + v / -b.z + w / -c.z
			var index := y * _size.x + x
			if near > _depth[index]:
				if alpha >= 1.0:
					_depth[index] = near
					_color[index] = color
				else:
					_color[index] = _color[index].lerp(color, alpha)
