extends Node


func _ready() -> void:
	_bind_key(&"move_forward", KEY_W)
	_bind_key(&"move_back", KEY_S)
	_bind_key(&"move_left", KEY_A)
	_bind_key(&"move_right", KEY_D)
	_bind_key(&"jump", KEY_SPACE)
	# One finger per job on the jetpack: the thumb goes up, the little finger goes down.
	_bind_key(&"ascend", KEY_SPACE)
	_bind_key(&"descend", KEY_SHIFT)
	_bind_key(&"descend", KEY_CTRL, KEY_LOCATION_LEFT)
	_bind_key(&"descend", KEY_C)
	# On the ground only; in the air these keys just descend.
	_bind_key(&"crouch", KEY_CTRL, KEY_LOCATION_LEFT)
	_bind_key(&"crouch", KEY_C)
	# Climber only.
	_bind_key(&"grab", KEY_SHIFT)
	_bind_key(&"reload", KEY_R)
	_bind_key(&"weapon_primary", KEY_1)
	_bind_key(&"weapon_pistol", KEY_2)
	_bind_key(&"weapon_knife", KEY_3)
	_bind_key(&"weapon_last", KEY_Q)
	_bind_mouse(&"weapon_previous", MOUSE_BUTTON_WHEEL_UP)
	_bind_mouse(&"weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_bind_key(&"pause", KEY_ESCAPE)
	_bind_mouse(&"fire", MOUSE_BUTTON_LEFT)
	_bind_mouse(&"ads", MOUSE_BUTTON_RIGHT)


func _bind_key(action: StringName, key: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.location = location
	_bind(action, event)


func _bind_mouse(action: StringName, button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	_bind(action, event)


func _bind(action: StringName, event: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)
