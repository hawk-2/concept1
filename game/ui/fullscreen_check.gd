extends CheckBox


func _ready() -> void:
	text = "Fullscreen"
	set_pressed_no_signal(Settings.fullscreen)
	toggled.connect(Settings.set_fullscreen)
	Settings.fullscreen_changed.connect(set_pressed_no_signal)
