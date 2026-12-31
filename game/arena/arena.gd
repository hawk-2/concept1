extends Node3D
## Builds map collision deterministically for the server and the client.

const RuinLayout := preload("res://arena/maps/ruin_layout.gd")
const BARRIER_THICKNESS := 1.0
const CELL := RuinLayout.CELL
const FOOTPRINT := RuinLayout.FOOTPRINT
const STREET := CELL - FOOTPRINT
const BOUND := RuinLayout.BOUND
const CEILING := RuinLayout.CEILING
const ROW_NAMES := RuinLayout.ROW_NAMES
const HEIGHTS := RuinLayout.HEIGHTS

@export var layout: Script = RuinLayout

## Tint by height level: low roofs read pale, high roofs read warm/red.
const LEVEL_COLORS: Dictionary = {
	3.0: Color(0.78, 0.80, 0.84),
	6.0: Color(0.80, 0.72, 0.56),
	9.0: Color(0.80, 0.55, 0.36),
	12.0: Color(0.72, 0.33, 0.29),
}

const GROUND_COLOR := Color(0.20, 0.21, 0.23)
const ROOF_COLOR := Color(0.14, 0.15, 0.17)
const PROP_COLOR := Color(0.42, 0.45, 0.50)
const SPAWN_COLORS: Array[Color] = [Color(1.0, 0.72, 0.15), Color(0.2, 0.85, 1.0)]

@onready var _sun: DirectionalLight3D = $Sun
@onready var _level: Node3D = $Level

var _wall_mats := {}
var _roof_mats := {}
var _ground_mat: StandardMaterial3D
var _prop_mat: StandardMaterial3D
var _barrier_mat: Material
var _ceiling_mat: StandardMaterial3D


func _ready() -> void:
	_sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	_wall_mats.clear()
	_roof_mats.clear()
	_ground_mat = _flat(GROUND_COLOR)
	_prop_mat = _flat(PROP_COLOR)
	_barrier_mat = load("res://arena/blue_barrier.tres")
	_ceiling_mat = StandardMaterial3D.new()
	_ceiling_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ceiling_mat.albedo_color = Color(0.45, 0.65, 1.0, 0.08)
	_ceiling_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ceiling_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_build_ground()
	_build_buildings()
	_build_boundary()
	_build_props()
	_build_perches()
	_build_spawn_markers()


## Height of a lot's main roof.
func building_height(c: int, r: int) -> float:
	assert(c >= 1 and c <= layout.COLUMNS and r >= 1 and r <= layout.ROW_NAMES.size(), "cell out of range")
	return layout.height_at(Vector2i(c, r))


func cell_center(c: int, r: int) -> Vector3:
	return layout.cell_center(Vector2i(c, r))


func cell_name(c: int, r: int) -> String:
	return layout.ROW_NAMES[r - 1] + str(c)


func get_spawn_transform(slot: int) -> Transform3D:
	return Transform3D(Basis.looking_at(layout.SPAWN_DIRECTIONS[slot], Vector3.UP), layout.SPAWNS[slot])


func get_target_transform() -> Transform3D:
	return Transform3D(Basis.looking_at(layout.TARGET_DIRECTION, Vector3.UP), layout.TARGET)


## True when the roof edge of cell (c, r) on side `dir` (a Vector3 along one axis) can be
## left on foot: open air across the roof edge at head height and street ground below.
func is_edge_open(c: int, r: int, dir: Vector3) -> bool:
	var h := building_height(c, r)
	var bounds: AABB = layout.primary_bounds(Vector2i(c, r))
	if not bounds.has_volume():
		return false
	var edge := cell_center(c, r) + bounds.get_center() + dir * (bounds.size.dot(dir.abs()) * 0.5)
	edge.y = 0.0
	var street: float = layout.CELL - layout.FOOTPRINT
	var space := get_world_3d().direct_space_state
	var across := PhysicsRayQueryParameters3D.create(
		edge + Vector3(0.0, h + 0.5, 0.0), edge + dir * (street - 0.5) + Vector3(0.0, h + 0.5, 0.0), 1)
	if not space.intersect_ray(across).is_empty():
		return false
	var down := PhysicsRayQueryParameters3D.create(
		edge + dir * (street * 0.5) + Vector3(0.0, h, 0.0), edge + dir * (street * 0.5) + Vector3(0.0, -0.5, 0.0), 1)
	var hit := space.intersect_ray(down)
	if hit.is_empty():
		return false
	return hit.collider.is_in_group("ground")


func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	m.metallic = 0.0
	return m


func _wall_mat(h: float) -> StandardMaterial3D:
	if not _wall_mats.has(h):
		_wall_mats[h] = _flat((LEVEL_COLORS.get(h, PROP_COLOR) as Color).darkened(0.25))
	return _wall_mats[h]


func _roof_mat(h: float) -> StandardMaterial3D:
	if not _roof_mats.has(h):
		var roof := _flat((LEVEL_COLORS.get(h, PROP_COLOR) as Color).darkened(0.3))
		roof.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		_roof_mats[h] = roof
	return _roof_mats[h]


func _add_body(name: String, center: Vector3, size: Vector3, mat: Material, layer: int, groups: Array[String]) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = center
	for g in groups:
		body.add_to_group(g)

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)

	var mesh := MeshInstance3D.new()
	var mesh_box := BoxMesh.new()
	mesh_box.size = size
	mesh_box.material = mat
	mesh.mesh = mesh_box
	body.add_child(mesh)
	_level.add_child(body)
	return body


func _build_ground() -> void:
	_add_body("Ground", Vector3(0.0, -0.5, 0.0), Vector3((layout.BOUND + 2.0) * 2.0, 1.0, (layout.BOUND + 2.0) * 2.0), _ground_mat, 1, ["ground"])


func _build_buildings() -> void:
	for r in range(1, layout.ROW_NAMES.size() + 1):
		for c in range(1, layout.COLUMNS + 1):
			var cell := Vector2i(c, r)
			var bounds: AABB = layout.primary_bounds(cell)
			var h := bounds.end.y
			var origin := cell_center(c, r)
			if bounds.has_volume():
				var body := _add_body(cell_name(c, r), origin + bounds.get_center(), bounds.size,
					_wall_mat(h), 1, ["building"])
				body.set_meta("cell", cell)
				body.set_meta("height", h)
				_add_roof_marker(body, bounds.size, h)

			for part: Array in layout.parts_at(cell):
				var local_box: AABB = part[1]
				var piece := _add_body(part[0], origin + local_box.get_center(), local_box.size,
					_prop_mat, 1, ["structure"])
				piece.set_meta("cell", cell)
				piece.set_meta("part", part[0])
				piece.rotation = part_rotation(part)


## Supplemental boxes may carry a pitch or a full Euler rotation.
static func part_rotation(part: Array) -> Vector3:
	if part.size() <= 3:
		return Vector3.ZERO
	var angle: Variant = part[3]
	return angle if angle is Vector3 else Vector3(0.0, 0.0, float(angle))


func _add_roof_marker(body: StaticBody3D, size: Vector3, h: float) -> void:
	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var plate := BoxMesh.new()
	plate.size = Vector3(size.x, 0.06, size.z)
	plate.material = _roof_mat(h)
	roof.mesh = plate
	roof.position.y = size.y * 0.5 + 0.02
	body.add_child(roof)

	var label := Label3D.new()
	label.name = "CellName"
	label.text = body.name
	label.font_size = 100
	label.pixel_size = 0.016
	label.outline_size = 9
	label.outline_modulate = Color(0.05, 0.05, 0.08)
	label.position = Vector3(0.0, size.y * 0.5 + 0.08, -minf(size.z * 0.5 - 0.7, 2.6))
	label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	label.hide()
	body.add_child(label)



func _build_boundary() -> void:
	var half: float = layout.BOUND + BARRIER_THICKNESS * 0.5
	var length: float = (layout.BOUND + BARRIER_THICKNESS) * 2.0
	var wall_size := Vector3(length, layout.CEILING, BARRIER_THICKNESS)
	var side := _barrier_mat
	_add_body("WallNorth", Vector3(0.0, layout.CEILING * 0.5, -half), wall_size, side, 2, ["boundary"])
	_add_body("WallSouth", Vector3(0.0, layout.CEILING * 0.5, half), wall_size, side, 2, ["boundary"])
	var wall_rot := Vector3(BARRIER_THICKNESS, layout.CEILING, length)
	_add_body("WallWest", Vector3(-half, layout.CEILING * 0.5, 0.0), wall_rot, side, 2, ["boundary"])
	_add_body("WallEast", Vector3(half, layout.CEILING * 0.5, 0.0), wall_rot, side, 2, ["boundary"])
	_add_body("Ceiling", Vector3(0.0, layout.CEILING + BARRIER_THICKNESS * 0.5, 0.0),
		Vector3(length, BARRIER_THICKNESS, length), _ceiling_mat, 2, ["boundary"])


func _build_props() -> void:
	for i: int in layout.ROOF_PROPS.size():
		var bounds: AABB = layout.roof_prop_bounds(layout.ROOF_PROPS[i])
		_add_body("RoofProp%d" % i, bounds.get_center(), bounds.size, _prop_mat, 1, ["cover"])



func _build_perches() -> void:
	for part: Array in layout.perch_parts():
		var bounds: AABB = part[1]
		_add_body(part[0], bounds.get_center(), bounds.size, _prop_mat, 1, ["perch"])


func _build_spawn_markers() -> void:
	for slot in range(2):
		var xform := get_spawn_transform(slot)
		var marker := MeshInstance3D.new()
		marker.name = "SpawnMarker%d" % slot
		marker.add_to_group("spawn_marker")
		marker.set_meta("slot", slot)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.9
		ring.outer_radius = 1.2
		var m := StandardMaterial3D.new()
		m.albedo_color = SPAWN_COLORS[slot]
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material = m
		marker.mesh = ring
		marker.position = xform.origin + Vector3(0.0, 0.06, 0.0)
		_level.add_child(marker)
