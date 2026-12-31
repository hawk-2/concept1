extends Node

const Scene := preload("res://ui/visor/visor_hud.tscn")
const Visor := preload("res://ui/visor/visor_hud.gd")
const DuelHud := preload("res://ui/duel_hud.gd")
const Icons := preload("res://ui/visor/visor_icons.gd")

var _failed := 0
var _checks := 0
var _rematches := 0
var _leaves := 0


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
		push_error(what)


func _ready() -> void:
	var hud := Scene.instantiate() as Visor
	add_child(hud)
	hud.set_process(false)
	await get_tree().process_frame
	_check(hud is DuelHud, "Match scene's DuelHud cast accepts the visor")
	for method: StringName in [&"set_player_state", &"set_match_state", &"set_health", &"show_banner", &"flash_hit", &"show_damage_from"]:
		_check(hud.has_method(method), "%s exists" % method)
	hud.rematch_pressed.connect(func() -> void: _rematches += 1)
	hud.leave_pressed.connect(func() -> void: _leaves += 1)

	hud.set_player_state({"rig": 0, "fuel": 0.35, "ammo": 7, "ads": true, "wall_ctx": "GRAB"})
	_check(hud._rig == 0 and is_equal_approx(hud._charge, 0.35), "Jetpack fuel is tracked")
	_check(hud._ads and not hud._grip and hud._ammo == 7, "ADS, ammo and jetpack grip state")
	hud.set_player_state({"rig": 1, "transfer_ready": 0.62, "wall_ctx": "GRAB", "ads": false})
	_check(hud._grip and not hud._ads and is_equal_approx(hud._charge, 0.62), "Climber grip and leap charge")
	hud.set_player_state({"rig": 1, "wall_ctx": "TRANSFER"})
	_check(hud._grip, "Climber can take a transfer")
	hud.set_player_state({"rig": 1, "wall_ctx": "HOLD", "transfer_ready": 1.0})
	_check(not hud._grip and is_equal_approx(hud._rest(hud._charge_age), 1.0), "Grip dims, full charge initially bright")
	hud.set_health(25)
	_check(hud._health == 25 and is_equal_approx(hud._health_age, 0.0), "Damage brightens health")
	hud.set_health(150)
	hud._process(1.4)
	_check(is_equal_approx(hud._rest(hud._health_age), Visor.REST_ALPHA), "Idle full health fades")
	_check(is_equal_approx(hud._rest(hud._charge_age), Visor.REST_ALPHA), "Idle full charge fades")

	hud.set_player_state({"ammo": 0, "reloading": true})
	hud._process(0.8)
	_check(hud._reloading and is_equal_approx(hud._reload_fraction, 0.5), "Contract reload timer fills the magazine")
	hud.set_player_state({"reloading": true, "reload_progress": 0.71})
	hud._process(0.1)
	_check(is_equal_approx(hud._reload_fraction, 0.71), "Explicit reload progress overrides the clock")
	hud.set_player_state({"ammo": 30, "reloading": false})
	_check(not hud._reloading and hud._ammo == 30 and hud._reload_fraction == 0.0, "Reload resets")

	_check_weapons(hud)

	hud.set_match_state({"phase": "waiting"}, 0)
	_check(hud._state_icon == &"waiting", "Waiting icon")
	hud.set_match_state({"phase": "waiting", "opponent_left": true}, 0)
	_check(hud._state_icon == &"left", "Departed opponent icon while waiting")
	hud.set_match_state({"phase": "countdown", "time_left": 2.1}, 0)
	_check(hud._state_icon == &"countdown" and hud._clock == "3", "Countdown icon and seconds")
	hud.set_match_state({"phase": "playing", "scores": [1, 3], "time_left": 125.2}, 1)
	_check(hud._score == "3   /   1" and hud._clock == "2:05", "Score ordered by local slot and formatted clock")
	hud.set_match_state({"phase": "playing", "present": [false, true]}, 1)
	_check(hud._state_icon == &"left", "Departed opponent icon during play")
	hud.set_match_state({"phase": "playing", "sudden_death": true}, 1)
	_check(hud._state_icon == &"sudden" and hud._clock.is_empty(), "Sudden-death icon")
	hud.set_match_state({"phase": "playing", "practice": true}, 0)
	_check(hud._score.is_empty() and hud._clock.is_empty(), "Practice omits score and timer")

	# The hit feedback layer owns these marks now; the calls stay for DuelHud's interface.
	hud.flash_hit(true)
	hud.show_damage_from(PI)
	_check(not "_hit_left" in hud and not "_damage" in hud, "The visor keeps no hit mark or damage arc of its own")
	var banners := {"1 Jetpack   2 Climber": &"rigs", "Jetpack": &"jetpack", "Climber": &"climber", "Eliminated": &"eliminated", "Opponent disconnected. Waiting for another player.": &"left"}
	for value: String in banners:
		hud.show_banner(value, 1.0)
		_check(hud._banner_icon == banners[value] and hud._fallback.is_empty(), "Mapped banner %s" % value)
	hud.show_banner("Unmapped event", 0.25)
	_check(hud._banner_icon.is_empty() and hud._fallback == "Unmapped event", "Unknown banner falls back to text")
	hud._process(0.3)
	_check(hud._banner_seconds <= 0.0, "Banner expires")

	hud.set_match_state({"phase": "ended", "winner": 0}, 0)
	_check(hud._result_icon == &"victory", "Victory icon")
	_check(hud._rematch_action.visible and hud._leave_action.visible, "End actions visible")
	_check(Icons.PATHS.has(&"rematch") and Icons.PATHS.has(&"leave"), "End actions have vector icons")
	hud._rematch_action.pressed.emit()
	hud._leave_action.pressed.emit()
	_check(_rematches == 1 and _leaves == 1 and hud._rematch_action.disabled, "End actions emit and local rematch vote latches")
	hud.set_match_state({"phase": "ended", "winner": 0, "rematch_votes": [true, false]}, 1)
	_check(hud._result_icon == &"defeat" and not hud._rematch_action.disabled, "Defeat icon and remote vote")
	hud.set_match_state({"phase": "ended", "practice": true}, 0)
	_check(hud._result_icon == &"flag" and not hud._rematch_action.visible and hud._leave_action.visible, "Neutral result and practice leave")
	_check(hud._leave_action.get_rect().end.y < hud._view.y / 3.0, "End actions stay above the middle third")
	_check_glass(hud)
	_check_blur(hud)
	await _check_clear_view(hud)
	await get_tree().process_frame
	print("%s Visor: %d checks, %d failed" % ["FAIL" if _failed else "PASS", _checks, _failed])
	get_tree().quit(1 if _failed else 0)


func _check_weapons(hud: Visor) -> void:
	var w := Visor.Tuning.Weapon
	for method: StringName in [&"set_weapon", &"set_weapon_ammo", &"set_primary", &"set_scoped"]:
		_check(hud.has_method(method), "%s exists" % method)
	hud.set_primary(w.RIFLE)
	hud.set_weapon(w.RIFLE)
	hud.set_weapon_ammo(w.RIFLE, 21)
	hud.set_weapon_ammo(w.PISTOL, 9)
	_check(hud._ammo == 21 and hud._ammo_text == "21", "Ammo of the weapon in hand")
	hud.set_weapon(w.PISTOL)
	_check(hud._weapon == w.PISTOL and hud._ammo == 9 and hud._ammo_text == "09", "Switching shows that weapon's ammo")
	_check(hud._switch_left > 0.0 and hud._switch_glint.visible, "A switch flashes the latch")
	hud._process(Visor.SELECT_TIME + 0.01)
	_check(not hud._switch_glint.visible, "The switch highlight is short")
	hud.set_player_state({"ammo": 8})
	_check(hud._magazines[w.PISTOL] == 8 and hud._magazines[w.RIFLE] == 21, "The old ammo call feeds the weapon in hand")
	hud.set_weapon(w.KNIFE)
	hud.set_player_state({"reloading": true})
	_check(hud._ammo_text.is_empty() and not hud._reloading, "The knife shows no ammo and never reloads")
	hud.set_primary(w.SNIPER)
	_check(hud._primary == w.SNIPER and hud._weapon == w.KNIFE, "A new primary stays put away")
	hud.set_weapon(w.SNIPER)
	_check(hud._ammo == 5, "The sniper starts full")
	hud.set_player_state({"reloading": true})
	hud._process(1.3)
	_check(is_equal_approx(hud._reload_fraction, 0.5), "Reload runs at the sniper's pace")
	hud.set_player_state({"reloading": false})
	hud.set_scoped(true)
	_check(not hud._marks.visible, "The scope hides the crosshair")
	hud.set_weapon(w.PISTOL)
	_check(hud._marks.visible, "Switching away from the sniper restores the crosshair")
	hud.set_primary(w.PISTOL)
	_check(hud._primary == w.SNIPER, "Only a rifle or sniper can be primary")
	hud.set_primary(w.RIFLE)
	hud.set_weapon(w.RIFLE)
	hud.set_weapon_ammo(w.RIFLE, 30)


func _check_glass(hud: Visor) -> void:
	for pixels: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(1280, 800), Vector2(1920, 1200), Vector2(2560, 1080), Vector2(3440, 1440)]:
		var view := pixels / minf(pixels.x / 1280.0, pixels.y / 720.0)
		var middle := view * 0.5
		hud._fit(view)
		var still := true
		var on_screen := true
		for column: int in 81:
			for row: int in 46:
				var point := view * Vector2(column / 80.0, row / 45.0)
				var source := Visor.glass_source(point, view)
				on_screen = on_screen and Rect2(Vector2.ZERO, view).grow(0.001).has_point(source)
				if absf(point.x - middle.x) <= middle.x * 0.54:
					still = still and source == point
		_check(still and Visor.glass_source(middle, view) == middle, "Zero glass offset in the middle at %s" % pixels)
		_check(on_screen, "Glass never samples off screen at %s" % pixels)
		_check(Visor.glass_source(Vector2.ZERO, view).distance_to(Vector2.ZERO) > 15.0, "The sides curve at %s" % pixels)
		for key: StringName in Visor.SEATS:
			var size: Vector2 = Visor.SEATS[key][2]
			var frame := hud._seat(key)
			var inside := true
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				inside = inside and Rect2(Vector2.ZERO, view).grow(-2.0).has_point(frame * (corner * size * 0.5))
			_check(inside, "%s stays on screen at %s" % [key, pixels])
		_check(hud._seat(&"charge").origin.x < 50.0 and hud._seat(&"blade").origin.x > view.x - 50.0, "Instruments sit in the corners at %s" % pixels)
	var dark := Visor.graded(0.06)
	_check(dark >= 0.058 and Visor.graded(0.12) - dark > 0.05, "The grade keeps shadow detail")


func _check_blur(hud: Visor) -> void:
	var still := Transform3D.IDENTITY
	var turned := Transform3D(Basis(Vector3.UP, 0.05), Vector3.ZERO)
	_check(Visor.blur_turn(still, still, 1.0 / 60.0, false) == Basis.IDENTITY, "No blur when still")
	_check(Visor.blur_turn(still, turned, 1.0 / 60.0, true) == Basis.IDENTITY, "No blur on the sights")
	var slow := Visor.blur_turn(still, turned, 1.0 / 60.0, false)
	var fast := Visor.blur_turn(still, Transform3D(Basis(Vector3.UP, 0.05 * 60.0 / 144.0), Vector3.ZERO), 1.0 / 144.0, false)
	_check(slow != Basis.IDENTITY and slow.is_equal_approx(fast), "Same blur at 60 and 144 fps")
	_check(Visor.blur_turn(still, Transform3D(Basis(Vector3.UP, 1.5), Vector3.ZERO), 1.0 / 60.0, false) == Basis.IDENTITY, "No blur on a view jump")
	_check(Visor.blur_turn(still, Transform3D(turned.basis, Vector3(9, 0, 0)), 1.0 / 60.0, false) == Basis.IDENTITY, "No blur on a respawn move")
	_check(Visor.blur_turn(still, turned, 0.5, false) == Basis.IDENTITY, "No blur after a stall")
	hud.set_health(150)
	_check(hud._skip_blur > 0, "A spawn skips the blur")
	var camera := Camera3D.new()
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	(box.mesh as BoxMesh).size = Vector3.ONE * 0.1
	box.position = Vector3(0.1, -0.1, -0.4)
	camera.add_child(box)
	add_child(camera)
	var outlines := Visor.held_outlines(camera, camera.find_children("*", "MeshInstance3D", true, false), Vector2(1.0, 0.5625), Vector2(320, 180))
	_check(outlines.size() == 1 and Geometry2D.is_point_in_polygon(Vector2(200, 130), outlines[0])
		and not Geometry2D.is_point_in_polygon(Vector2(160, 90), outlines[0]), "Held things are masked where they appear")
	camera.queue_free()


# Needs a window: over a flat picture, only instruments and marks may stand out.
func _check_clear_view(hud: Visor) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var under := CanvasLayer.new()
	under.layer = hud.layer - 1
	var flat := ColorRect.new()
	flat.color = Color(0.5, 0.5, 0.5)
	flat.set_anchors_preset(Control.PRESET_FULL_RECT)
	under.add_child(flat)
	add_child(under)
	hud.set_match_state({"phase": "playing", "practice": true}, 0)
	hud.show_banner("", 0.0)
	hud._resize()
	for index: int in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	var scaling := Vector2(picture.get_size()) / hud._view
	var taken: Array[Rect2] = [Rect2(hud._view * 0.5 - Vector2(14, 14), Vector2(28, 28))]
	for key: StringName in Visor.SEATS:
		taken.append(Rect2(hud._seat(key).origin, Vector2.ZERO).grow(34.0))
	var covered := 0
	for y: int in range(0, picture.get_height(), 2):
		for x: int in range(0, picture.get_width(), 2):
			var color := picture.get_pixel(x, y)
			if absf(color.get_luminance() - 0.5) > 0.06:
				var point := Vector2(x, y) / scaling
				if not taken.any(func(area: Rect2) -> bool: return area.has_point(point)):
					covered += 1
	_check(covered == 0, "Nothing but instruments covers the view (%d pixels)" % covered)
	under.queue_free()
