extends Node3D

const Player = preload("res://player/player.gd")
const SPAWN := Vector3(0, 0.04, 7)

@onready var _player: Player = $Player
@onready var _readout: Label = $Overlay/Readout
@onready var _reticle: Label = $Overlay/Reticle
@onready var _rig_controls: Label = $Overlay/RigControls


func _ready() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#344b66")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d1dfef")
	environment.ambient_light_energy = 0.55
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	_add_box(Vector3(0, -0.5, 0), Vector3(60, 1, 60), Color("#556474"))
	_add_box(Vector3(-6, 1.5, -3), Vector3(8, 3, 8), Color("#9a6f53"))
	_add_box(Vector3(6, 2.5, -3), Vector3(8, 5, 8), Color("#527c87"))
	_add_box(Vector3(7, 4.5, -13), Vector3(5, 9, 5), Color("#536690"))
	_add_box(Vector3(-5, 6, -14), Vector3(5, 12, 5), Color("#5e6087"))
	_add_box(Vector3(8, 1, 0), Vector3(0.4, 2, 4), Color("#a87d49"))
	_add_box(Vector3(5.5, 2.15, 0), Vector3(5.4, 0.3, 4), Color("#a87d49"))
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_player.step(_player.sample_command(), delta)
	if _player.global_position.y < -8.0:
		_spawn(_player.rig)
	var state := _player.get_hud_state()
	var status := "Reloading" if state["reloading"] else "%d/%d ammo" % [state["ammo"], state["mag"]]
	var movement_status := "Jet fuel %d%%" % (state["fuel"] * 100.0)
	_rig_controls.text = "Jetpack · Space jump, hold to rise · Shift, Ctrl or C descend"
	if _player.rig == Player.Rig.CLIMBER:
		_rig_controls.text = "Climber · Shift grab or grapple · WASD climb where you look · Space launch from wall"
		var context: String = state["wall_ctx"]
		movement_status = "%s    Transfer charge %d%%" % [context, state["transfer_ready"] * 100.0]
	_readout.text = "%s    %s    %.1f m/s" % [status, movement_status, state["speed"]]
	_reticle.visible = not state["ads"]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_TAB and event.pressed and not event.echo:
		var next_rig := Player.Rig.CLIMBER if _player.rig == Player.Rig.JETPACK else Player.Rig.JETPACK
		_spawn(next_rig)
	elif event.is_action_pressed(&"pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed(&"fire") and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _spawn(rig: int) -> void:
	_player.respawn(Transform3D(Basis.IDENTITY, SPAWN), rig)


func _add_box(center: Vector3, size: Vector3, color: Color) -> void:
	var box := StaticBody3D.new()
	box.collision_layer = 1
	box.collision_mask = 0
	box.position = center
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var visible_box := MeshInstance3D.new()
	visible_box.mesh = mesh
	box.add_child(visible_box)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	box.add_child(collider)
	add_child(box)
