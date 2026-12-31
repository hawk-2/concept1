extends Node
## The local player's own shadow: a second copy of the body that only the shadow maps see, posed as the
## opponent would see it. Remote players get none; their body casts its own.

const Cyborg = preload("res://player/body/cyborg.gd")
const Tuning = preload("res://core/tuning.gd")

var figure: Cyborg # made when first wanted
var _player: CharacterBody3D
var _arms: Node # back_arms.gd of the same player
var _motion := Cyborg.Motion.new()


static func attach(player: CharacterBody3D, arms: Node) -> Node:
	var shadow := (load("res://player/body/own_shadow.gd") as GDScript).new() as Node
	shadow.name = "OwnShadow"
	shadow._player = player
	shadow._arms = arms
	player.add_child(shadow)
	return shadow


func _ready() -> void:
	# The carbine also names the weapon: it tells the heavy stab, sent as it winds up, from a slash.
	_player.carbine.shot.connect(func(_from: Vector3, _way: Vector3, kind: int) -> void:
		if figure == null:
			return
		if kind == Tuning.Weapon.KNIFE_HEAVY:
			figure.wind_up()
		else:
			figure.shoot(kind))


func _process(delta: float) -> void:
	if _player.is_local:
		draw.call_deferred(delta) # after the view has settled, like the player's own drawing


func draw(delta: float) -> void:
	# The arms were taken away (the film swaps them): their new owner brings its own shadow.
	if not is_instance_valid(_arms):
		queue_free()
		return
	# A camera outside the head draws the real body, which casts by itself.
	if not _player.is_local or not _player.alive or _player.show_own_body or not _player.is_inside_tree():
		if figure != null:
			figure.root.hide()
		return
	if figure == null:
		figure = Cyborg.new()
		figure.rig = _player.rig
		figure.slot = _player.color_slot()
		figure.armour = _player.armour_id()
		figure.shadow_only = true
		add_child(figure)
	if figure.rig != _player.rig or figure.slot != _player.color_slot() or figure.armour != _player.armour_id():
		figure.dress(_player.rig, _player.color_slot(), _player.armour_id())
	if not figure.root.visible:
		figure.reset()
	var look: Vector2 = _player.view_look()
	_motion.position = _player.view_position()
	_motion.yaw = look.x
	_motion.pitch = look.y
	_motion.velocity = _player.velocity
	_motion.mode = _player.mode as Cyborg.Mode
	_motion.wall = _player.wall_n
	_motion.boost = _player.is_boosting()
	_motion.ads = _player.carbine.ads
	_motion.reloading = _player.carbine.is_reloading()
	_motion.crouched = _player.crouched
	_motion.weapon = _player.carbine.weapon
	figure.pose(_motion, delta)
	_arms.hang_shadow(figure, delta)
