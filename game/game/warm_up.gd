extends Node3D
## Draws, once and too small to cover a pixel, every material that play would otherwise show for the first time
## in the middle of a fight. A shader program is built on the frame its first draw happens, so the
## first shot, hit, reload and boost each stalled a frame. This runs in the frame the local player
## spawns, which is a loading frame, and frees itself as soon as that frame is drawn. Nothing it
## draws covers a pixel and the pools are emptied before the next frame.

static var enabled := true

const Cyborg = preload("res://player/body/cyborg.gd")

const REACH := 1.0 # metres in front of the camera where the zero-size instances sit
const SHRUNK := 1e-9 # label size in metres per pixel: too small to cover a pixel
# Not zero: an instance with an empty box can be dropped before it is drawn.
const TINY := Basis(Vector3(1e-6, 0, 0), Vector3(0, 1e-6, 0), Vector3(0, 0, 1e-6))
const PICTURE_EYE := Vector3(90.0, 80.0, 90.0)
const DIGITS := "0123456789"
# A lamp near a mesh needs another build of its shader, so each copy is drawn twice: once plain
# and once on a private layer under a lamp that lights nothing else.
const LAMP_LAYER := 1 << 19

var _effects: Node3D
var _hit_fx: Node3D
var _wind: CanvasItem
var _label: Label3D
var _label_text: String
var _label_pixel_size: float
var _label_transform: Transform3D
var _proxies: Array[GeometryInstance3D] = []
var _seen := {} # material sets already copied from the arena


func run(arena: Node3D, effects: Node3D, hit_fx: Node3D, marks: Control, player: Node3D, target: Node3D,
		wind: CanvasItem) -> void:
	_effects = effects
	_hit_fx = hit_fx
	_wind = wind
	var camera: Camera3D = player.camera
	var front: Vector3 = camera.global_position - camera.global_basis.z * REACH
	var view: Node3D = player.carbine.view
	# The rifle (with its next pass), sight, flash, dropped magazine and both arms.
	for part: Node in view.find_children("*", "MeshInstance3D", true, false):
		_copy(part, front)
	if target != null:
		# The label builds its own mesh, so it is shrunk instead of copied and moved into view.
		_label = target._label
		_label_pixel_size = _label.pixel_size
		_label_transform = _label.transform
		_label.pixel_size = SHRUNK
		_label.global_position = front
		# Changing health later must not rasterize new digits.
		_label_text = _label.text
		_label.text = DIGITS
	_bodies(front)
	# The parts of the arena that are behind the player.
	for part: Node in arena.find_children("*", "GeometryInstance3D", true, false):
		var key := _material_key(part)
		if not key.is_empty() and not _seen.has(key):
			_seen[key] = true
			_copy(part, front)
	marks.warm_up()
	_effects.warm_up(front)
	_hit_fx.warm_up(front)
	for part: Node in _effects.get_children() + _hit_fx.get_children():
		_copy(part, front)
	var lamp := OmniLight3D.new()
	lamp.top_level = true
	lamp.light_cull_mask = LAMP_LAYER
	lamp.light_energy = 0.001
	lamp.omni_range = 1.0
	add_child(lamp)
	lamp.global_position = front
	_picture()
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_finish, CONNECT_ONE_SHOT)


# Both bodies with rifle, outline and flames, whoever comes to wear them. Loading them here also keeps the
# opponent's first spawn free of disk reads.
func _bodies(front: Vector3) -> void:
	for kind in 2:
		var body: Cyborg = Cyborg.create(self, kind, 1 - kind, true)
		if kind == 1:
			body.show_arms(body.rest_arms())
		for part in body.meshes():
			_copy(part, front)
		# They also stand in the picture below, with boosters lit, so their meshes and maps are in graphics memory.
		var motion := Cyborg.Motion.new()
		motion.mode = Cyborg.Mode.FLY
		motion.position = PICTURE_EYE - PICTURE_EYE.normalized() * 5.0 + Vector3(kind * 1.4 - 0.7, -1.0, 0.7 - kind * 1.4)
		for _i in 8:
			body.pose(motion, 0.1)
		if kind == 1:
			body.show_arms(body.rest_arms())


# A draw that covers no pixel leaves the big maps and meshes out of graphics memory, and the first look down
# a new street then stalls. One tiny picture of the whole city in full detail brings them in.
func _picture() -> void:
	var small := SubViewport.new()
	small.size = Vector2i(128, 128)
	small.mesh_lod_threshold = 0.0
	small.positional_shadow_atlas_size = 0
	small.render_target_update_mode = SubViewport.UPDATE_ONCE
	var eye := Camera3D.new()
	eye.cull_mask &= ~LAMP_LAYER
	eye.fov = 50.0
	eye.far = 300.0
	small.add_child(eye)
	add_child(small)
	eye.look_at_from_position(PICTURE_EYE, Vector3.ZERO)
	eye.make_current()


# Meshes that compile the same program: same materials, vertex format, instancing and shadow use.
func _material_key(node: Node) -> String:
	var geometry := node as GeometryInstance3D
	if not geometry.is_visible_in_tree():
		return ""
	var mesh: Mesh = null
	var instanced := geometry is MultiMeshInstance3D
	if instanced and (geometry as MultiMeshInstance3D).multimesh != null:
		mesh = (geometry as MultiMeshInstance3D).multimesh.mesh
	elif geometry is MeshInstance3D:
		mesh = (geometry as MeshInstance3D).mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return ""
	var key := "%s %d" % [instanced, geometry.cast_shadow]
	for surface: int in mesh.get_surface_count():
		var material := geometry.material_override
		if material == null and not instanced:
			material = (geometry as MeshInstance3D).get_surface_override_material(surface)
		if material == null:
			material = mesh.surface_get_material(surface)
		var format := (mesh as ArrayMesh).surface_get_format(surface) if mesh is ArrayMesh else 0
		key += " %d %d" % [material.get_instance_id() if material != null else 0, format]
	return key


# A shrunk copy keeps the mesh, every surface material and the shadow setting, so the programs
# it builds are the ones play will use.
func _copy(source: Node, at: Vector3) -> void:
	_proxy(source, at, 1)
	_proxy(source, at, LAMP_LAYER)


func _proxy(source: Node, at: Vector3, layers: int) -> void:
	var proxy: GeometryInstance3D = null
	if source is MultiMeshInstance3D:
		if (source as MultiMeshInstance3D).multimesh == null:
			return
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = (source as MultiMeshInstance3D).multimesh
		proxy = batch
	elif source is MeshInstance3D:
		var original := source as MeshInstance3D
		if original.mesh == null:
			return
		var single := MeshInstance3D.new()
		single.mesh = original.mesh
		# A billboard ignores its node's scale (the lamp halos), so its quad itself is shrunk.
		var flat := original.material_override as BaseMaterial3D
		if flat != null and flat.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
			var dot := QuadMesh.new()
			dot.size = Vector2.ONE * 1e-6
			single.mesh = dot
		for surface: int in single.mesh.get_surface_count():
			single.set_surface_override_material(surface, original.get_surface_override_material(surface))
		proxy = single
	else:
		return
	var geometry := source as GeometryInstance3D
	proxy.top_level = true
	proxy.layers = layers
	proxy.material_override = geometry.material_override
	proxy.cast_shadow = geometry.cast_shadow
	proxy.extra_cull_margin = 0.1
	add_child(proxy)
	proxy.global_transform = Transform3D(TINY, at)
	_proxies.append(proxy)


func _on_pre_draw() -> void:
	# The wind hides itself again in the next update, so it is shown here, after process.
	if is_instance_valid(_wind):
		_wind.visible = true


func _finish() -> void:
	RenderingServer.frame_pre_draw.disconnect(_on_pre_draw)
	_restore()
	for proxy: GeometryInstance3D in _proxies:
		proxy.queue_free()
	_proxies.clear()
	if is_instance_valid(_effects):
		_effects.clear()
	if is_instance_valid(_hit_fx):
		_hit_fx.clear()
	queue_free()


func _restore() -> void:
	if is_instance_valid(_label):
		_label.pixel_size = _label_pixel_size
		_label.transform = _label_transform
		# A health change in this very frame has already replaced the digits.
		if _label.text == DIGITS:
			_label.text = _label_text
		_label = null
	if is_instance_valid(_wind):
		_wind.visible = false


func _exit_tree() -> void:
	# Leaving the match in the loading frame ends the draw before frame_post_draw.
	_restore()
