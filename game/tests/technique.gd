extends Node3D
## What the technique checks share: a floor at height 0, a body, and plain commands at 60 Hz.

const Tuning = preload("res://core/tuning.gd")
const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const PLAYER = preload("res://player/player.tscn")
const DELTA := 1.0 / 60.0
const W := Vector2(0, -1)
const S := Vector2(0, 1)
const A := Vector2(-1, 0)
const D := Vector2(1, 0)

var failed := 0
var player: Player


func setup() -> void:
	box(Vector3(0, -1, 0), Vector3(400, 2, 400))
	player = PLAYER.instantiate() as Player
	add_child(player)
	await get_tree().physics_frame


## Overridden: the checks themselves.
func check() -> void:
	pass


func expect(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	failed += int(not ok)


func box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	body.position = center
	add_child(body)
	return body


func step(cmd: PlayerCommand) -> void:
	await get_tree().physics_frame
	player.step(cmd, DELTA)


func run(cmd: PlayerCommand, ticks: int) -> void:
	for _i in ticks:
		await step(cmd)


## Runs until done, and says how many ticks that took; -1 when it never was.
func until(cmd: PlayerCommand, done: Callable, limit := 300) -> int:
	for i in limit:
		if done.call():
			return i
		await step(cmd)
	return limit if done.call() else -1


func keys(move := Vector2.ZERO, look := Vector3.FORWARD) -> PlayerCommand:
	var cmd := PlayerCommand.new()
	cmd.move = move
	var way := look.normalized()
	cmd.yaw = atan2(-way.x, -way.z)
	cmd.pitch = asin(way.y)
	return cmd


## One tick of Space, over the given keys.
func press_space(cmd: PlayerCommand) -> void:
	cmd.jump = true
	cmd.ascend = true
	cmd.jump_pressed = true
	await step(cmd)
	cmd.jump = false
	cmd.ascend = false
	cmd.jump_pressed = false


func place(feet: Vector3, rig: int, settle := 3) -> void:
	await get_tree().physics_frame
	player.respawn(Transform3D(Basis.IDENTITY, feet), rig)
	await run(keys(), settle)


## In the air with the engine on, at cruise along the keys.
func fly(feet: Vector3, move := W, ticks := 60) -> void:
	await place(feet, Player.Rig.JETPACK, 1)
	await press_space(keys(move))
	await run(keys(move), ticks)
	player.global_position = feet
	player.jetpack.fuel = 1.0


## Shift twice, the presses this many ticks apart. The second is left down when "hold" is set.
func cut(cmd: PlayerCommand, gap := 13, hold := false) -> void:
	cmd.descend = true
	cmd.grab = true
	await run(cmd, 5)
	cmd.descend = false
	cmd.grab = false
	await run(cmd, gap - 5)
	cmd.descend = true
	cmd.grab = true
	await step(cmd)
	cmd.descend = hold
	cmd.grab = hold


func level() -> float:
	return Vector2(player.velocity.x, player.velocity.z).length()


func flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0, vector.z)
