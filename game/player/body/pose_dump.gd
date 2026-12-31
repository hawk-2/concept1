extends Node3D
## Writes posed bodies as plain triangles, so they can be pictured with no window (art/cyborg/render_pose.py).
## godot --headless --path game res://player/body/pose_dump.tscn -- <folder>
## Saves knife.json: the knife's guard, cuts and draw on a body seen by others.
## Saves rim.json: both bodies to be read against near black and against bright concrete.

const Cyborg = preload("res://player/body/cyborg.gd")
const Rig = preload("res://player/body/body_rig.gd")
const Colors = preload("res://player/body/colors.gd")
const Tuning = preload("res://core/tuning.gd")
const STEP := 1.0 / 120.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if not args.is_empty() else ProjectSettings.globalize_path("res://../../shots")
	_knife(folder)
	_rim(folder)
	get_tree().quit()


func _body(kind: int, slot: int) -> Cyborg:
	var body := Cyborg.new()
	body.rig = kind
	body.slot = slot
	body.set_process(false)
	add_child(body)
	return body


func _run(body: Cyborg, m: Cyborg.Motion, seconds: float) -> void:
	for _i in roundi(seconds / STEP):
		body.pose(m, STEP)


func _knife(folder: String) -> void:
	# Label, what starts it, seconds after.
	var poses := [["guard", "", 0.0], ["slash_wound", "slash", 0.0], ["slash_end", "slash", 0.07], ["backhand_end", "back", 0.07],
		["heavy_wind_up", "heavy", 0.2], ["heavy_stab", "heavy", 0.34], ["draw_55", "draw", 0.55], ["draw_70", "draw", 0.70], ["draw_90", "draw", 0.90]]
	var panels: Array = []
	for pose: Array in poses:
		var body := _body(1 if pose[0].begins_with("draw") else 0, 0)
		var m := Cyborg.Motion.new()
		m.mode = Cyborg.Mode.GROUND
		m.weapon = Tuning.Weapon.KNIFE
		if pose[1] == "draw":
			m.weapon = Tuning.Weapon.RIFLE
		_run(body, m, 1.2)
		match pose[1]:
			"slash":
				body.shoot()
				body._shot_age = 0.065
				_run(body, m, pose[2] if pose[2] > 0.0 else STEP)
			"back":
				body.shoot()
				_run(body, m, 0.6)
				body.shoot()
				body._shot_age = 0.065
				_run(body, m, pose[2])
			"heavy":
				body.wind_up()
				_run(body, m, pose[2])
			"draw":
				m.weapon = Tuning.Weapon.KNIFE
				_run(body, m, float(Tuning.WEAPONS[Tuning.Weapon.KNIFE]["draw"]) * (pose[2] - 0.5))
		panels.append({"label": pose[0], "meshes": meshes(body), "boxes": []})
		body.free()
	save(folder.path_join("knife.json"), panels)


func _rim(folder: String) -> void:
	var panels: Array = []
	for bg: String in ["black", "concrete"]:
		for kind in 2:
			var body := _body(kind, 0)
			var m := Cyborg.Motion.new()
			m.mode = Cyborg.Mode.GROUND
			m.yaw = 0.3 if kind == 0 else -0.5
			_run(body, m, 1.0)
			panels.append({"label": "%s on %s" % [Cyborg.KINDS[kind], bg], "bg": bg, "meshes": meshes(body), "boxes": []})
			body.free()
	save(folder.path_join("rim.json"), panels)


## The drawn meshes of a body where they are now, in world space.
static func meshes(body: Cyborg) -> Array:
	var list := [_posed(body._skin, body._rows, body.root.global_position, ModelSetPath.light(body))]
	var held: String = Tuning.WEAPONS[body._held]["name"]
	var gun_light := "res://combat/rifle/rifle_light.png" if body._held == Tuning.Weapon.RIFLE else "res://combat/weapons/%s_body_light.png" % held
	list.append(_posed(body._gun, body._rows, body.root.global_position, gun_light))
	if body._arms != null and body._arms.visible:
		list.append(_posed(body._arms, body._arm_rows, body.root.global_position, ""))
	return list


class ModelSetPath:
	static func light(body: Cyborg) -> String:
		return preload("res://player/body/model_set.gd").path(Cyborg.KINDS[body.rig] + "_light.png")


static func _posed(node: MeshInstance3D, rows: PackedVector4Array, origin: Vector3, light: String) -> Dictionary:
	var arrays := node.mesh.surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normal: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var part: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var color: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var v := PackedFloat32Array()
	var n := PackedFloat32Array()
	var c := PackedFloat32Array()
	var t := PackedFloat32Array()
	for i in at.size():
		var row := int(part[i].x + 0.5) * 3
		for k in 3:
			var r := rows[row + k]
			var axis := Vector3(r.x, r.y, r.z)
			v.append(axis.dot(at[i]) + r.w + origin[k])
			n.append(axis.dot(normal[i]))
		c.append_array([color[i].r, color[i].g, color[i].b])
		t.append_array([uv[i].x, uv[i].y])
	return {"v": v, "n": n, "c": c, "uv": t, "i": arrays[Mesh.ARRAY_INDEX],
		"light": ProjectSettings.globalize_path(light) if not light.is_empty() else ""}


static func save(path: String, panels: Array) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"panels": panels, "paint": _paint()}))
	print("saved ", path)


static func _paint() -> Dictionary:
	var out := {}
	for name: String in Colors.SETS[0]:
		var value: Variant = Colors.SETS[0][name]
		out[name] = [value.r, value.g, value.b] if value is Color else value
	return out
