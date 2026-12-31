extends HBoxContainer
## One sensitivity row: name, slider, typeable value. Reads and writes one field of the Settings autoload.

var setting: String = ""
var slider: HSlider
var value_edit: LineEdit

var _format: String = "%.2f"


func setup(label_text: String, setting_name: String, min_value: float, max_value: float, step: float, format: String = "%.2f") -> void:
	_format = format
	setting = setting_name
	name = setting_name.capitalize().replace(" ", "") + "Slider"

	var title: Label = Label.new()
	title.text = label_text
	title.custom_minimum_size = Vector2(80, 0)
	title.tooltip_text = "Same scale as Valorant" if setting_name == "mouse_sens" else ""
	add_child(title)

	slider = HSlider.new()
	slider.name = "Slider"
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(180, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(slider)

	value_edit = LineEdit.new()
	value_edit.name = "Value"
	value_edit.custom_minimum_size = Vector2(70, 0)
	value_edit.select_all_on_focus = true
	value_edit.text_submitted.connect(func(_text: String) -> void: value_edit.release_focus())
	value_edit.focus_exited.connect(_on_value_typed)
	add_child(value_edit)

	# Typed values may go past the end of the slider.
	slider.allow_greater = true
	_refresh()
	slider.value_changed.connect(_on_value_changed)
	# The other menu may have changed the setting while this one was hidden.
	visibility_changed.connect(_refresh)


func _refresh() -> void:
	var stored: Variant = Settings.get(setting)
	if stored is float or stored is int:
		slider.set_value_no_signal(float(stored))
	_show_value(slider.value)


func set_value(value: float) -> void:
	slider.value = value


func get_value() -> float:
	return slider.value


func _on_value_typed() -> void:
	var typed: String = value_edit.text.strip_edges().replace(",", ".")
	if typed.is_valid_float():
		slider.value = float(typed)
	_show_value(slider.value)


func _on_value_changed(value: float) -> void:
	_show_value(value)
	Settings.set(setting, value)
	if Settings.has_method("save"):
		Settings.save()


func _show_value(value: float) -> void:
	value_edit.text = _format % value
