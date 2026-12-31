extends Node
## One planar mirror for the standing water on the street (y = 0). A quarter-size view from a
## camera mirrored below the street sees only the large shapes, the sky, lamps and the other
## player. The street reprojects the last picture from the camera pose it was drawn with, so
## while the view moves the picture is drawn every second or third frame, not every frame.
## Turn ENABLED off to fall back to the sky.

const ENABLED := true
## Visual layer the mirror camera sees; large ruin meshes add themselves to it.
const MIRROR_LAYER := 1 << 10
const SCALE := 0.25
const MAX_HEIGHT := 16.0
const MAX_REACH := 45.0
## Frames between pictures while the view rests, moves, or moves fast (a boost or a flick).
const RATE_REST := 2
const RATE_MOVE := 2
const RATE_FAST := 3
const FAST_SPEED := 12.0 # Metres per second of the eye.
const FAST_TURN := 2.0 # Radians per second of the view.
const LEVEL_MASK := 1
## Where the lower screen is checked for water, as shares of the width and the height.
const PROBES := [Vector2(0.05, 0.97), Vector2(0.5, 0.97), Vector2(0.95, 0.97), Vector2(0.25, 0.7), Vector2(0.75, 0.7)]

var active := true
var material: ShaderMaterial
var _viewport: SubViewport
var _camera: Camera3D
var _last := Transform3D()
var _frame := 0
var _shown := false
var _water := false # A ray from the eye reaches the water: found in the physics step
var _picture := Projection() # View-projection the last picture was drawn with
var _speed := 0.0
var _turn := 0.0
var _players: Array[Node3D] = []


func setup(street: ShaderMaterial) -> void:
	material = street
	if not ENABLED or DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		set_process(false)
		set_physics_process(false)
		return
	_viewport = SubViewport.new()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.positional_shadow_atlas_size = 0
	_viewport.size = Vector2i(480, 270)
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.cull_mask = MIRROR_LAYER
	_viewport.add_child(_camera)
	_camera.current = true
	material.set_shader_parameter(&"mirror_tex", _viewport.get_texture())
	Settings.quality_changed.connect(_read_settings)
	_read_settings()


## The master switch: off shows the sky colour in every pool until the next call.
func set_active(on: bool) -> void:
	if _viewport == null:
		return
	active = on
	if not on:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_use(false)


func _read_settings() -> void:
	set_active(Settings.mirror)


# The street samples the mirror only while it holds a current picture.
func _use(on: bool) -> void:
	if on != _shown:
		_shown = on
		material.set_shader_parameter(&"use_mirror", on)


# Water counts as in view only where a ray from the eye reaches it unbroken by the level.
func _physics_process(_delta: float) -> void:
	if not active:
		return
	var eye := get_viewport().get_camera_3d()
	if eye == null or eye.global_position.y > MAX_HEIGHT:
		_water = false
		return
	var origin := eye.global_position
	var screen := get_viewport().get_visible_rect().size
	var space := eye.get_world_3d().direct_space_state
	for probe: Vector2 in PROBES:
		var ray := eye.project_ray_normal(Vector2(screen.x * probe.x, screen.y * probe.y))
		if ray.y >= -0.02:
			continue
		var reach := -origin.y / ray.y
		if reach >= MAX_REACH:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray * (reach + 0.5), LEVEL_MASK)
		var hit := space.intersect_ray(query)
		# The street props stand on the water, so a hit low on a wall or box still counts.
		if hit.is_empty() or (hit.position as Vector3).y < 0.6:
			_water = true
			return
	_water = false


func _process(delta: float) -> void:
	if not active:
		return
	var eye := get_viewport().get_camera_3d()
	if eye == null or not _water:
		_use(false)
		return
	_frame += 1
	var pose := eye.global_transform
	var step := _last.origin.distance_to(pose.origin)
	var turned := _last.basis.orthonormalized().inverse() * pose.basis.orthonormalized()
	var angle := 2.0 * acos(clampf(absf(turned.get_rotation_quaternion().w), 0.0, 1.0))
	if delta > 0.0:
		# A short average, so one long frame does not count as speed.
		_speed = lerpf(_speed, step / delta, 0.35)
		_turn = lerpf(_turn, angle / delta, 0.35)
	var resting := step < 0.0005 and angle < 0.0005
	_last = pose
	var every := RATE_REST if resting else (RATE_FAST if _speed > FAST_SPEED or _turn > FAST_TURN else RATE_MOVE)
	# A figure that the water can show moves at the full rate whatever the view does.
	if _frame % 120 == 1:
		_adopt_players()
	if not resting and every > 1 and _player_in_sight(pose.origin):
		every = 1
	if _frame % every != 0:
		return
	var size := Vector2i(get_viewport().get_visible_rect().size * SCALE).max(Vector2i(64, 36))
	if _viewport.size != size:
		_viewport.size = size
	var flip := Vector3(1.0, -1.0, 1.0)
	# Mirrored in y; negating the up axis keeps the basis right-handed.
	_camera.global_transform = Transform3D(
		Basis(pose.basis.x * flip, -(pose.basis.y * flip), pose.basis.z * flip), pose.origin * flip)
	_camera.fov = eye.fov
	_camera.keep_aspect = eye.keep_aspect
	_camera.near = eye.near
	_camera.far = eye.far
	_picture = _camera.get_camera_projection() * Projection(_camera.global_transform.affine_inverse())
	material.set_shader_parameter(&"mirror_vp", _picture)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_use(true)


func _player_in_sight(eye: Vector3) -> bool:
	for player in _players:
		# On the street and within reach: its reflection would be seen to step.
		if is_instance_valid(player) and player.visible and player.global_position.y < 8.0 \
				and player.global_position.distance_to(eye) < MAX_REACH:
			return true
	return false


# The opponent shows in the water; the local rifle and hands never join this layer.
func _adopt_players() -> void:
	_players.clear()
	for node: Node in get_tree().root.find_children("*", "CharacterBody3D", true, false):
		if node.get("is_local") != false:
			continue
		_players.append(node)
		for visual: VisualInstance3D in node.find_children("*", "VisualInstance3D", true, false):
			visual.layers |= MIRROR_LAYER
