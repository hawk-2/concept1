extends Node3D
## Every movement technique has one file in tests/techniques, so one can be taken out with its rule.
## Run: godot --headless --fixed-fps 60 --path game res://tests/technique_test.tscn [-- --only=<file name part>]

const DIR := "res://tests/techniques/"
const Technique = preload("res://tests/technique.gd")


func _ready() -> void:
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	var failed := 0
	for file in DirAccess.get_files_at(DIR):
		if not file.ends_with(".gd") or not only.is_empty() and not only in file:
			continue
		var part: Technique = load(DIR + file).new()
		add_child(part)
		print("--- ", file.get_basename())
		await part.setup()
		await part.check()
		failed += part.failed
		part.queue_free()
		await get_tree().physics_frame
	print("Technique checks finished with %d failure(s)." % failed)
	get_tree().quit(mini(failed, 1))
