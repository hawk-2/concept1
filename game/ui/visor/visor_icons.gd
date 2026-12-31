extends RefCounted
## Wire symbols share a 24-unit grid, clipped corners and a charcoal keyline.

const PATHS := {
	&"health": "9,2 15,2 15,9 22,9 22,15 15,15 15,22 9,22 9,15 2,15 2,9 9,9 9,2",
	&"jetpack": "9,4 12,2 15,4 15,17 9,17 9,4;9,7 4,7 2,10 2,17 6,17 6,7;15,7 20,7 22,10 22,17 18,17 18,7;4,20 4,22;12,20 12,23;20,20 20,22",
	&"climber": "4,20 19,5;11,5 19,5 19,13;5,13 3,11 3,5 6,2;11,21 13,23 19,23 22,20",
	&"grip": "4,14 4,4 7,4 8,12 9,2 12,2 12,11 14,3 17,3 16,12 19,6 21,7 19,16 15,22 9,22 3,17 2,13 4,12 7,15",
	&"magazine": "7,3 17,3 17,15 15,22 7,22 7,3;6,3 18,3;6,22 16,22",
	&"f1": "2,7 2,17;2,7 9,7;2,11 7,11;14,10 17,7 17,17;14,17 20,17",
	&"f2": "2,7 2,17;2,7 9,7;2,11 7,11;13,9 15,7 19,7 21,9 21,11 13,16 13,17 21,17",
	&"clock": "8,2 16,2 22,8 22,16 16,22 8,22 2,16 2,8 8,2;12,5 12,12 17,15",
	&"countdown": "4,2 20,2;4,22 20,22;6,2 6,6 12,12 18,6 18,2;6,22 6,18 12,12 18,18 18,22;9,19 15,19",
	&"waiting": "9,2 15,2 17,4 17,9 15,11 9,11 7,9 7,4 9,2;3,22 3,17 7,14;21,22 21,17 17,14;9,18 10,18;12,18 13,18;15,18 16,18",
	&"left": "7,2 13,2 15,4 15,9 13,11 7,11 5,9 5,4 7,2;2,21 2,17 6,14 12,14;15,17 23,17;20,14 23,17 20,20",
	&"flag": "5,22 5,3 20,3 17,8 20,13 5,13",
	&"victory": "6,3 18,3 18,11 15,15 9,15 6,11 6,3;5,5 2,5 2,9 6,12;19,5 22,5 22,9 18,12;12,15 12,21;7,21 17,21",
	&"defeat": "12,2 21,5 21,13 17,18 12,22 7,18 3,13 3,5 12,2;8,9 12,13 16,9;8,13 12,17 16,13",
	&"eliminated": "6,3 18,3 22,7 22,14 17,17 17,22 7,22 7,17 2,14 2,7 6,3;6,9 9,12 6,12 6,9;18,9 15,12 18,12 18,9;10,19 10,22;14,19 14,22",
	&"sudden": "12,2 23,21 1,21 12,2;12,9 12,14;12,17 12,18",
	&"rematch": "21,10 21,6 17,3 7,3 3,7 3,9;16,7 21,11 24,7;3,14 3,18 7,21 17,21 21,17 21,15;0,17 3,13 8,17",
	&"leave": "11,4 4,4 4,21 11,21;9,12 22,12;17,7 22,12 17,17",
	&"link": "2,13 2,17 5,20 9,20 14,15 14,11;10,13 10,9 15,4 19,4 22,7 22,11;8,16 16,8",
	&"signal": "2,19 2,15;7,19 7,12;12,19 12,9;17,19 17,6;22,19 22,3",
	&"ruin": "1,21 23,21;3,21 3,5 7,5 7,8 11,8 11,5 16,5 16,9 21,9 21,21;8,21 8,16 12,12 16,16 16,21",
	&"cyber": "1,21 23,21;2,21 2,12 7,12 7,21;9,21 9,6 15,4 15,21;12,5 12,1;17,21 17,9 22,9 22,21;11,10 13,10;11,14 13,14;19,13 20,13;19,17 20,17",
	&"target": "8,2 16,2 22,8 22,16 16,22 8,22 2,16 2,8 8,2;9,6 15,6 18,9 18,15 15,18 9,18 6,15 6,9 9,6;11,12 13,12",
	&"bot_easy": "4,6 20,6 22,8 22,17 18,21 6,21 2,17 2,8 4,6;12,6 12,2;6,12 9,12;15,12 18,12;9,17 15,17",
	&"bot_hard": "4,6 20,6 22,8 22,17 18,21 6,21 2,17 2,8 4,6;8,6 6,2;16,6 18,2;6,10 10,13;18,10 14,13;8,18 12,16 16,18",
	&"film": "3,4 21,4 21,20 3,20 3,4;7,4 7,20;17,4 17,20;3,9 7,9;3,15 7,15;17,9 21,9;17,15 21,15;10,9 15,12 10,15 10,9",
}

# Flat steel faces with a bright machined bevel.
const SILHOUETTES := {
	&"rifle": ["1,8 5,11 8,11 8,9 18,9 18,10 23,10 23,12 18,12 17,14 14,14 14,18 11,18 10,14 7,14 6,17 3,17 4,13 1,12", "5,11 8,11 8,9 18,9 18,11 9,11 8,13 5,13"],
	&"sniper": ["0.5,10 5,11 8,9 13,9 14,10 23.5,10 23.5,12 15,12 13,14 10,14 8,17 5,17 6,13 1,15", "6,6 7,5 14,5 15,6 15,8 7,8 6,7;15,10 23.5,10 23.5,11 14,11"],
	&"pistol": ["3,6 21,6 21,11 19,12 12,12 11,15 9,15 8,20 3,20 4,13 3,11", "3,6 21,6 21,8 3,8;10,12 12,12 11,15 9,15"],
	&"knife": ["1,11 8,11 8,9 10,9 10,10 23,10 18,15 10,15 10,16 8,16 8,14 1,14", "10,10 23,10 18,13 10,13;1,11 8,11 8,12 1,12"],
}

const CELL := 96
const COLUMNS := 8

static var _atlas: ImageTexture
static var _regions: Dictionary = {}


static func banner_icon(value: String) -> StringName:
	match value:
		"1 Jetpack   2 Climber":
			return &"rigs"
		"Jetpack":
			return &"jetpack"
		"Climber":
			return &"climber"
		"Eliminated":
			return &"eliminated"
		"Opponent disconnected. Waiting for another player.", "Disconnected from server":
			return &"left"
		"Starting practice server", "Starting server", "Waking the server, retrying":
			return &"waiting"
		"Starting invite tunnel", "Invite tunnel ready":
			return &"link"
		"cloudflared was not found. Hosting locally.", "Could not start cloudflared. Hosting locally.", "Invite tunnel stopped. Hosting locally.":
			return &"sudden"
		_:
			if value.begins_with("Connecting to "):
				return &"signal"
			return &""


static func paint(surface: Control, key: StringName, origin: Vector2, height: float, color: Color) -> void:
	if _atlas == null:
		_build_atlas()
	var bounds := Rect2(origin - Vector2.ONE * height * 0.625, Vector2.ONE * height * 1.25)
	surface.draw_texture_rect_region(_atlas, bounds, _regions[key], color)


static func texture(key: StringName) -> AtlasTexture:
	if _atlas == null:
		_build_atlas()
	var icon := AtlasTexture.new()
	icon.atlas = _atlas
	icon.region = _regions[key]
	# Weapons are long and low: trim the empty rows so a button can draw them large.
	if SILHOUETTES.has(key):
		icon.region = icon.region.grow_individual(0, -CELL / 4.0, 0, -CELL / 4.0)
	return icon


static func _build_atlas() -> void:
	var rows := ceili(float(PATHS.size() + SILHOUETTES.size()) / COLUMNS)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % [
		CELL * COLUMNS, CELL * rows, 30 * COLUMNS, 30 * rows,
	]
	var index := 0
	for key: StringName in PATHS.keys() + SILHOUETTES.keys():
		@warning_ignore("integer_division")
		var cell := Vector2i(index % COLUMNS, index / COLUMNS)
		_regions[key] = Rect2(cell * CELL, Vector2i.ONE * CELL)
		svg += '<g transform="translate(%d,%d)" fill="none" stroke-linecap="square" stroke-linejoin="bevel">' % [
			cell.x * 30 + 3, cell.y * 30 + 3,
		]
		if SILHOUETTES.has(key):
			var faces: Array = SILHOUETTES[key]
			svg += '<polygon points="%s" fill="#a7adb1" stroke="#14181a" stroke-width="2"/>' % faces[0]
			for bevel: String in (faces[1] as String).split(";"):
				svg += '<polygon points="%s" fill="#ffffff" stroke="#dce1e4" stroke-width="0.5"/>' % bevel
		else:
			var lines := ""
			for path: String in (PATHS[key] as String).split(";"):
				lines += '<polyline points="%s"/>' % path
			svg += '<g stroke="#171613" stroke-width="3.5">%s</g>' % lines
			svg += '<g stroke="#ffffff" stroke-width="1.65">%s</g>' % lines
		svg += "</g>"
		index += 1
	svg += "</svg>"
	var bitmap := Image.new()
	var error := bitmap.load_svg_from_string(svg)
	if error == OK:
		_atlas = ImageTexture.create_from_image(bitmap)
	else:
		push_error("Visor icon atlas failed to load (%d)" % error)
