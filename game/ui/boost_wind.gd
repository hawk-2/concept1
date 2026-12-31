extends ColorRect
## Full-screen wind for fast jetpack flight. Call set_wind() every rendered frame.

const WIND_SHADER: Shader = preload("res://ui/boost_wind.gdshader")
const CENTER: Vector2 = Vector2(0.5, 0.5)
const FADE_IN_TIME: float = 0.12
const FADE_OUT_TIME: float = 0.3
const HIDE_BELOW: float = 0.004
## Flow speed at almost no strength, as a share of full speed.
const SLOW_FLOW: float = 0.6
## Farthest vanishing point from the screen centre, in screen heights.
const MAX_FOCUS_DISTANCE: float = 2.5

var _strength: float = 0.0
var _phase: float = 0.0
var _wind: ShaderMaterial = ShaderMaterial.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wind.shader = WIND_SHADER
	material = _wind
	visible = false


## target: 0 to 1, share of full wind speed. focus: vanishing point in screen UV.
## flow: 1 streams out of the focus, -1 streams into it.
func set_wind(target: float, focus: Vector2, delta: float, flow: float = 1.0) -> void:
	var goal: float = clampf(target, 0.0, 1.0)
	var fade_time: float = FADE_IN_TIME if goal > _strength else FADE_OUT_TIME
	_strength = move_toward(_strength, goal, delta / fade_time)
	if _strength < HIDE_BELOW:
		visible = false
		return
	if not visible:
		# A fresh start keeps the numbers small and each gust different.
		_phase = 10.0 + randf() * 20.0
		visible = true
	_phase += delta * flow * lerpf(SLOW_FLOW, 1.0, _strength)
	_wind.set_shader_parameter(&"strength", _strength)
	_wind.set_shader_parameter(&"phase", _phase)
	var aspect: Vector2 = Vector2(size.x / maxf(size.y, 1.0), 1.0)
	_wind.set_shader_parameter(&"aspect", aspect)
	if focus.is_finite():
		var offset: Vector2 = ((focus - CENTER) * aspect).limit_length(MAX_FOCUS_DISTANCE)
		_wind.set_shader_parameter(&"focus", CENTER + offset / aspect)
