extends Label
## In a player's first three matches: which rig they have and its two main keys, at the top, for 6 s.

const MenuStyle := preload("res://ui/menu_style.gd")

const SECONDS := 6.0
const FADE := 1.0
const MATCHES := 3
## Used until Settings has an int "intro_matches".
const LOCAL_PATH := "user://intro.cfg"

var left := 0.0
var _playing := false


func _init() -> void:
	name = "IntroBanner"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var look := LabelSettings.new()
	look.font_size = 22
	look.outline_size = 6
	look.outline_color = Color(0, 0, 0, 0.9)
	label_settings = look
	# Below the score, clock and banner icons, far above the crosshair.
	position.y = 140.0
	size.y = 32.0


func follow(phase: String, rig: int) -> void:
	var playing := phase == "playing"
	if playing == _playing:
		# A rig changed while the banner is up.
		if visible:
			text = words(rig)
		return
	_playing = playing
	if not playing:
		left = 0.0
		visible = false
		return
	var seen := count()
	# Bot processes share the player's files and must not use up their matches.
	if seen >= MATCHES or _is_bot():
		return
	_store(seen + 1)
	text = words(rig)
	left = SECONDS
	modulate.a = 1.0
	visible = true


static func words(rig: int) -> String:
	var column := 1 if rig == 0 else 2
	var said := "JETPACK" if rig == 0 else "CLIMBER"
	# Rows 1 and 2: Space and Shift.
	for row: Array in [MenuStyle.CONTROL_ROWS[1], MenuStyle.CONTROL_ROWS[2]]:
		said += "      %s: %s" % [row[0], row[column]]
	return said


static func count() -> int:
	if "intro_matches" in Settings:
		return int(Settings.get("intro_matches"))
	var config := ConfigFile.new()
	config.load(LOCAL_PATH)
	return int(config.get_value("intro", "matches", 0))


static func _store(value: int) -> void:
	if "intro_matches" in Settings:
		Settings.set("intro_matches", value)
		Settings.save()
		return
	var config := ConfigFile.new()
	config.set_value("intro", "matches", value)
	config.save(LOCAL_PATH)


static func _is_bot() -> bool:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--bot=") or arg.begins_with("--fightbot="):
			return true
	return false


func _process(delta: float) -> void:
	if left <= 0.0:
		return
	left -= delta
	if left <= 0.0:
		visible = false
	elif left < FADE:
		modulate.a = left / FADE
