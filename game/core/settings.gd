extends Node

signal fullscreen_changed(enabled: bool)
## Any of the effect switches or the render scale changed.
signal quality_changed
## The arena choice changed. A running practice restarts on the new one.
signal map_changed

const Tuning = preload("res://core/tuning.gd")
const CONFIG_PATH := "user://settings.cfg"
## 3D resolution below 1.0 is scaled up bilinearly, the only upscaler of the Compatibility
## renderer; 1.0 draws 3D at the window size. The HUD and crosshair always draw at full size.
const MIN_RENDER_SCALE := 0.5
## With the cap on, taller windows draw 3D at this many lines and scale it up.
const CAP_LINES := 1080.0
## Under load the cap steps down towards FLOOR_LINES, and back up once there is room.
const FLOOR_LINES := 800.0
const STEP_LINES := 70.0
const HEAVY_MS := 13.0
## A step up must be predicted to stay under this, for CALM_WINDOWS windows in a row.
const ROOM_MS := 12.0
## A step costs one slow frame, so neither direction acts on a single window.
const HEAVY_WINDOWS := 2
const CALM_WINDOWS := 6
const WINDOW_SECONDS := 0.5
const UNFOCUSED_FPS := 30

## The line cap now in use; CAP_LINES unless the GPU is behind.
var lines := CAP_LINES
var adaptive := true:
	set(value):
		adaptive = value
		if not value:
			_set_lines(CAP_LINES)
## Off keeps the full frame rate in an unfocused window, for measuring tools.
var focus_cap := true
var _samples: Array[float] = []
var _window := 0.0
var _calm := 0
var _heavy := 0
var _skip := 0
var _capped_from := -1
var mouse_sens: float = Tuning.MOUSE_SENS # Valorant sensitivity
var ads_sens_mult: float = Tuning.ADS_SENS_MULT
var fov: float = Tuning.FOV
var ads_fov: float = Tuning.ADS_FOV
var camera_motion: float = 1.0 # 0 keeps the view still
var motion_blur := true
## The one default server. Never read from the settings file; "--server-url=" overrides it for a run.
var primary: int = 0 # Tuning.Weapon.RIFLE or SNIPER
var map: String = "cyber": # arena for Practice and Host
	set(value):
		if value != map:
			map = value
			map_changed.emit()
var practice_opponent: int = 0 # 0 target, 1 easy bot, 2 hard bot
var intro_matches := 0 # matches the rig banner has been shown in
var server_url: String = "wss://vertical-fps-playtest.fly.dev"
var fullscreen: bool
var render_scale := 1.0:
	set(value):
		var scaled := clampf(value, MIN_RENDER_SCALE, 1.0)
		if not is_equal_approx(scaled, render_scale):
			render_scale = scaled
			_apply_render_scale()
			quality_changed.emit()
## Off lets stronger machines draw 3D at every line of a screen taller than CAP_LINES.
var resolution_cap := true:
	set(value):
		if resolution_cap != value:
			resolution_cap = value
			_apply_render_scale()
			quality_changed.emit()
## Standing water reflects the street around it.
var mirror := true:
	set(value):
		if mirror != value:
			mirror = value
			quality_changed.emit()
## Ground mist and the glow under the lamps.
var mist := true:
	set(value):
		if mist != value:
			mist = value
			quality_changed.emit()
## Relief on walls within a few metres.
var parallax := true:
	set(value):
		if parallax != value:
			parallax = value
			quality_changed.emit()
## Caged work lamps, the shop sign and their light.
var lamps := true:
	set(value):
		if lamps != value:
			lamps = value
			quality_changed.emit()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	self.load()
	_apply_fullscreen()
	get_tree().root.size_changed.connect(_apply_render_scale)
	_apply_render_scale()
	if DisplayServer.get_name() == "headless":
		set_process(false)
	else:
		RenderingServer.viewport_set_measure_render_time(get_tree().root.get_viewport_rid(), true)


func _process(delta: float) -> void:
	var unfocused := focus_cap and (get_window().mode == Window.MODE_MINIMIZED or not DisplayServer.window_is_focused())
	if unfocused != (_capped_from >= 0):
		if unfocused:
			_capped_from = Engine.max_fps
			Engine.max_fps = UNFOCUSED_FPS
		else:
			Engine.max_fps = _capped_from
			_capped_from = -1
		_reset_samples()
	if unfocused or not adaptive or not resolution_cap:
		return
	# Readings arrive a few frames late, so the frames after a change are dropped.
	if _skip > 0:
		_skip -= 1
		return
	# GPU time leaves out the wait for vsync. Frame time stands in only where the driver reports none.
	var ms := RenderingServer.viewport_get_measured_render_time_gpu(get_tree().root.get_viewport_rid())
	if ms <= 0.0:
		var refresh := DisplayServer.screen_get_refresh_rate()
		ms = delta * 1000.0
		if ms <= 1100.0 / (refresh if refresh > 0.0 else 60.0):
			ms = minf(ms, HEAVY_MS)
	_samples.append(ms)
	_window += delta
	if _window < WINDOW_SECONDS:
		return
	_samples.sort()
	_adapt(_samples[_samples.size() / 2])
	_samples.clear()
	_window = 0.0


# One window's median: down when heavy twice running, up only after several windows with room.
func _adapt(median: float) -> void:
	var height := float(get_tree().root.size.y)
	var now := minf(lines, height)
	if median > HEAVY_MS:
		_calm = 0
		_heavy += 1
		if _heavy >= HEAVY_WINDOWS and now > FLOOR_LINES:
			_heavy = 0
			_set_lines(maxf(FLOOR_LINES, now - STEP_LINES))
		return
	_heavy = 0
	var next := minf(CAP_LINES, now + STEP_LINES)
	if next <= now or median * pow(next / now, 2.0) > ROOM_MS:
		_calm = 0
		return
	_calm += 1
	if _calm >= CALM_WINDOWS:
		_calm = 0
		_set_lines(next)


func _set_lines(value: float) -> void:
	if value != lines:
		lines = value
		_reset_samples()
		_apply_render_scale()


func _reset_samples() -> void:
	_samples.clear()
	_window = 0.0
	_skip = 4


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F11 or event.physical_keycode == KEY_F11:
			set_fullscreen(not fullscreen)
			get_viewport().set_input_as_handled()


func set_fullscreen(enabled: bool) -> void:
	fullscreen = enabled
	_apply_fullscreen()
	save()
	fullscreen_changed.emit(fullscreen)


func _apply_fullscreen() -> void:
	if DisplayServer.get_name() != "headless":
		get_tree().root.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED


## The 3D scale for a window of this height: the cap, then the player's own render scale.
func scale_for(height: float) -> float:
	var capped := minf(1.0, lines / maxf(height, 1.0)) if resolution_cap else 1.0
	return capped * render_scale


# The 3D picture alone is scaled; 2D keeps the window size, so the visor stays sharp.
func _apply_render_scale() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var viewport := get_tree().root
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale_for(viewport.size.y)


# Radians of view rotation per mouse count.
func look_scale(ads: bool) -> float:
	return deg_to_rad(Tuning.DEGREES_PER_COUNT) * mouse_sens * (ads_sens_mult if ads else 1.0)


func save() -> void:
	var config := ConfigFile.new()
	config.set_value("look", "valorant_sens", mouse_sens)
	config.set_value("look", "ads_sens_mult", ads_sens_mult)
	config.set_value("look", "fov", fov)
	config.set_value("look", "ads_fov", ads_fov)
	config.set_value("play", "primary", primary)
	config.set_value("play", "map", map)
	config.set_value("play", "practice_opponent", practice_opponent)
	config.set_value("play", "intro_matches", intro_matches)
	config.set_value("look", "camera_motion", camera_motion)
	config.set_value("look", "motion_blur", motion_blur)
	config.set_value("display", "fullscreen", fullscreen)
	config.set_value("quality", "render_scale", render_scale)
	config.set_value("quality", "resolution_cap", resolution_cap)
	config.set_value("quality", "mirror", mirror)
	config.set_value("quality", "mist", mist)
	config.set_value("quality", "parallax", parallax)
	config.set_value("quality", "lamps", lamps)
	var result := config.save(CONFIG_PATH)
	if result != OK:
		push_warning("Could not save settings: %s" % error_string(result))


func load() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	mouse_sens = float(config.get_value("look", "valorant_sens", mouse_sens))
	ads_sens_mult = float(config.get_value("look", "ads_sens_mult", ads_sens_mult))
	fov = float(config.get_value("look", "fov", fov))
	ads_fov = float(config.get_value("look", "ads_fov", ads_fov))
	# Headless runs are tests, servers and bots: they keep the defaults whatever the player last chose.
	if DisplayServer.get_name() != "headless":
		primary = clampi(int(config.get_value("play", "primary", primary)), 0, 1)
		map = str(config.get_value("play", "map", map))
		practice_opponent = clampi(int(config.get_value("play", "practice_opponent", practice_opponent)), 0, 2)
	intro_matches = int(config.get_value("play", "intro_matches", intro_matches))
	camera_motion = clampf(float(config.get_value("look", "camera_motion", camera_motion)), 0.0, 1.0)
	motion_blur = bool(config.get_value("look", "motion_blur", motion_blur))
	fullscreen = bool(config.get_value("display", "fullscreen", fullscreen))
	render_scale = float(config.get_value("quality", "render_scale", render_scale))
	resolution_cap = bool(config.get_value("quality", "resolution_cap", resolution_cap))
	mirror = bool(config.get_value("quality", "mirror", mirror))
	mist = bool(config.get_value("quality", "mist", mist))
	parallax = bool(config.get_value("quality", "parallax", parallax))
	lamps = bool(config.get_value("quality", "lamps", lamps))
