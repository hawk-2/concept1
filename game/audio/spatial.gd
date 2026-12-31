extends RefCounted
## Where a sound of the world or of the opponent is heard from. Godot pans and attenuates a 3D voice; what
## its stereo pan cannot tell (behind, below, above, round a corner) is a filter bus, chosen per voice.

const Tuning = preload("res://core/tuning.gd")
const BUS := &"Combat" # the limited bus everything ends in
const BEHIND := &"Behind"
const BELOW := &"Below"
const ABOVE := &"Above"
const BLOCKED := &"Blocked" # a building stands between
const PANNING := 2.0 # the project halves every voice's pan; this gives the full width back
const REAR := deg_to_rad(105.0) # further than this from straight ahead is behind
const STEEP := deg_to_rad(30.0) # further than this from level is above or below
const BLOCKED_DB := -7.0
const SKIN := 0.6 # metres short of the source, so the wall it sits on does not hide it


static func ensure_buses() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.5
		_add_bus(BUS, &"Master", [limiter])
	if AudioServer.get_bus_index(BEHIND) >= 0:
		return
	_add_bus(BEHIND, BUS, [_low_pass(2200.0)])
	_add_bus(BELOW, BUS, [_low_pass(1100.0)])
	var thin := AudioEffectHighPassFilter.new()
	thin.cutoff_hz = 450.0
	_add_bus(ABOVE, BUS, [thin])
	var quiet := AudioEffectAmplify.new()
	quiet.volume_db = BLOCKED_DB
	_add_bus(BLOCKED, BUS, [_low_pass(750.0), quiet])


static func voice(stream: AudioStream, volume_db: float, near: float, far: float, max_db := 0.0) -> AudioStreamPlayer3D:
	ensure_buses()
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.volume_db = volume_db
	player.unit_size = near
	player.max_distance = far
	player.max_db = max_db
	player.panning_strength = PANNING
	player.attenuation_filter_db = -12.0
	player.bus = BUS
	return player


## Puts the voice at the source and filters it by where that is for the listener.
static func aim(player: AudioStreamPlayer3D, at: Vector3) -> void:
	player.global_position = at
	var bus := bus_for(player, at)
	if player.bus != bus:
		player.bus = bus


static func bus_for(from: Node3D, at: Vector3) -> StringName:
	var camera := from.get_viewport().get_camera_3d()
	if camera == null:
		return BUS
	var ear := camera.global_position
	var offset := at - ear
	if offset.length() > SKIN * 2.0:
		var ray := PhysicsRayQueryParameters3D.create(ear, at - offset.normalized() * SKIN, Tuning.LEVEL_MASK)
		if not from.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			return BLOCKED
	return direction_bus(camera.global_basis, offset)


## The filter for a source `offset` from a listener facing as `basis`, with nothing in between.
static func direction_bus(basis: Basis, offset: Vector3) -> StringName:
	var level := Vector2(offset.x, offset.z)
	var ahead := Vector2(-basis.z.x, -basis.z.z)
	if level.length() > 1.0 and ahead.length() > 0.01 and absf(ahead.angle_to(level)) > REAR:
		return BEHIND
	var elevation := atan2(offset.y, level.length())
	if elevation < -STEEP and offset.length() > 2.5:
		return BELOW
	if elevation > STEEP and offset.length() > 2.5:
		return ABOVE
	return BUS


## Godot's inverse-distance level of a voice at `distance`, in dB over its file. For tests and the loudness table.
static func heard_db(volume_db: float, near: float, far: float, max_db: float, distance: float) -> float:
	if distance >= far:
		return -80.0
	var level := minf(volume_db + linear_to_db(near / maxf(distance, 0.01)), max_db)
	return level + linear_to_db(1.0 - distance / far)


static func _low_pass(hz: float) -> AudioEffectLowPassFilter:
	var filter := AudioEffectLowPassFilter.new()
	filter.cutoff_hz = hz
	return filter


static func _add_bus(name: StringName, send: StringName, effects: Array) -> void:
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, name)
	AudioServer.set_bus_send(index, send)
	for effect: AudioEffect in effects:
		AudioServer.add_bus_effect(index, effect)
