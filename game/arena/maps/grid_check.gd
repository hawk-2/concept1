extends Node
## Runs tests/arena_test.gd with the grid map in the city's place, so the grid
## meets every city rule (and the ruin runs as usual).
## godot --headless --path game res://arena/maps/grid_check.tscn


func _ready() -> void:
	var code := FileAccess.get_file_as_string("res://tests/arena_test.gd")
	code = code.replace("res://arena/maps/cyber_layout.gd", "res://arena/maps/grid_layout.gd")
	code = code.replace("res://arena/looks/cyber/cyber_look.gd", "res://arena/looks/grid/grid_look.gd")
	var script := GDScript.new()
	script.source_code = code
	var error := script.reload()
	if error != OK:
		print("RESULT: FAIL (arena_test did not load: %d)" % error)
		get_tree().quit(1)
		return
	var test := Node.new()
	test.set_script(script)
	add_child(test)
