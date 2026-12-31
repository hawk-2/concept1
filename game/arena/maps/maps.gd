extends RefCounted
## The city's environments, by the id sent over the net and saved in settings. One row each:
## layout, look, the look's style and what claws strike there (1 concrete, 2 steel).

const TABLE := {
	"concrete": {"layout": "res://arena/maps/cyber_layout.gd", "look": "res://arena/looks/cyber/cyber_look.gd",
		"style": "concrete", "surface": 1},
	"neon": {"layout": "res://arena/maps/grid_layout.gd", "look": "res://arena/looks/grid/grid_look.gd",
		"style": "grid", "surface": 2},
}
const IDS: Array[String] = ["concrete", "neon"]
const DEFAULT := "concrete"


## Anything unknown, such as an older "cyber" or "ruin", is the default.
static func id(name: String) -> String:
	return name if TABLE.has(name) else DEFAULT


## The id whose row is used: the default too when this build lacks the layout or the look.
static func resolve(name: String) -> String:
	var row: Dictionary = TABLE[id(name)]
	return id(name) if ResourceLoader.exists(row.layout) and ResourceLoader.exists(row.look) else DEFAULT


static func layout(name: String) -> Script:
	return load(TABLE[resolve(name)].layout)


static func surface(name: String) -> int:
	return TABLE[resolve(name)].surface


## Visuals only: a server never loads a look. A look without styles keeps its own.
static func dress(arena: Node3D, name: String) -> void:
	var row: Dictionary = TABLE[resolve(name)]
	var look := load(row.look) as Script
	look.set(&"style", row.style)
	look.new().apply(arena)
