extends RefCounted
## A Player with the parts the audio reads, built by hand: the player scene is not in this library.
## It sits in the tree, so its place is a global one; nothing of it takes a step.

const Player := preload("res://player/player.gd")
const Jetpack := preload("res://player/jetpack.gd")
const Carbine := preload("res://combat/carbine.gd")
const CameraMotion := preload("res://player/camera_motion.gd")
const WallClimber := preload("res://player/wall_climber.gd")


## `jetpack` may stand in for the player's jetpack script: the tests give it what jetpack.gd publishes.
static func make(parent: Node, local: bool, rig: int, jetpack: GDScript = Jetpack) -> Player:
	var player := Player.new()
	var head := Node3D.new()
	head.name = "Head"
	player.add_child(head)
	var camera := CameraMotion.new()
	camera.name = "Camera3D"
	head.add_child(camera)
	var carbine := Carbine.new()
	carbine.name = "Carbine"
	camera.add_child(carbine)
	var pack: Node = jetpack.new()
	pack.name = "Jetpack"
	player.add_child(pack)
	var climber := WallClimber.new()
	climber.name = "WallClimber"
	player.add_child(climber)
	var collider := CollisionShape3D.new()
	collider.name = "CollisionShape3D"
	collider.shape = CapsuleShape3D.new()
	player.add_child(collider)
	var body := Node3D.new()
	body.name = "BodyVisual"
	player.add_child(body)
	parent.add_child(player)
	player.is_local = local
	player.rig = rig
	player.mode = Player.Mode.AIR
	return player


static func discard(player: Player) -> void:
	if player != null:
		player.get_parent().remove_child(player)
		player.free()
