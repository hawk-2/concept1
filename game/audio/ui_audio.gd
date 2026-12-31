extends Node
## Menu move, confirm and back for every button in the game, wherever it is built. One line attaches it:
## preload("res://audio/ui_audio.gd").attach(get_tree())

const SOUND := "res://audio/ui/"
const LEVELS := {&"move": -24.0, &"confirm": -17.0, &"back": -17.0}
const BACK_WORDS := ["back", "close", "leave", "cancel", "resume", "quit"] # in a button's name or label

var _voices := {}


## Call once, before the menus are made. Returns the node, which lives under the root.
static func attach(tree: SceneTree) -> Node:
	var audio: Node = (load("res://audio/ui_audio.gd") as GDScript).new()
	audio.name = &"UiAudio"
	audio.process_mode = Node.PROCESS_MODE_ALWAYS # the pause menu clicks too
	tree.node_added.connect(audio._watch)
	tree.root.add_child.call_deferred(audio)
	return audio


func _ready() -> void:
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		_build_voices()


## &"move", &"confirm" or &"back".
func play(cue: StringName) -> void:
	if _voices.has(cue):
		_voices[cue].play()


func _build_voices() -> void:
	for cue: StringName in LEVELS:
		var voice := AudioStreamPlayer.new()
		voice.stream = load(SOUND + cue + ".wav")
		voice.volume_db = LEVELS[cue]
		add_child(voice)
		_voices[cue] = voice


func _watch(node: Node) -> void:
	var button := node as BaseButton
	if button == null:
		return
	button.pressed.connect(_pressed.bind(button))
	button.mouse_entered.connect(_moved.bind(button))
	button.focus_entered.connect(_moved.bind(button))


func _moved(button: BaseButton) -> void:
	if not button.disabled:
		play(&"move")


func _pressed(button: BaseButton) -> void:
	play(&"back" if is_back(button) else &"confirm")


static func is_back(button: BaseButton) -> bool:
	var label := String(button.name).to_lower()
	if button is Button:
		label += " " + (button as Button).text.to_lower()
	return BACK_WORDS.any(func(word: String) -> bool: return word in label)
