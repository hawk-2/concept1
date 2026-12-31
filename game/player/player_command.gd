class_name PlayerCommand
extends RefCounted

var seq: int
var move: Vector2
var yaw: float
var pitch: float
var jump: bool
var ascend: bool
var descend: bool
var crouch: bool
var boost: bool # always false: there is no booster, but other libraries still read it
var fire: bool
var ads: bool
var jump_pressed: bool
var grab: bool # held
var grab_pressed: bool
var reload_pressed: bool
var weapon: int = -1 # slot asked for this tick: 0 primary, 1 pistol, 2 knife; -1 keeps the current one
var primary: int = 0 # Tuning.Weapon.RIFLE or SNIPER, the primary this player carries
