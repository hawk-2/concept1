extends RefCounted
## Colours of a drawn player: accent lights by player slot, plates by the armour picked. Bodies, back arms,
## first-person hands and the rifle share them. Names are the shader parameters; every colour is `source_color`.

## The values of the "armour" setting, in the order of FINISHES.
const ARMOURS: Array[String] = ["black", "white"]
const LIGHTS: Array[Dictionary] = [
	# Slot 0: red lights.
	{"accent_color": Color(0.24, 0.002, 0.004), "glow_color": Color(1.0, 0.03, 0.015), "flame_color": Color(1.0, 0.20, 0.04),
		"glow_energy": 2.6, "glow_boost": 1.25},
	# Slot 1: blue lights.
	{"accent_color": Color(0.0, 0.115, 0.30), "glow_color": Color(0.004, 0.11, 1.0), "flame_color": Color(0.06, 0.34, 1.0),
		"glow_energy": 2.4, "glow_boost": 1.0},
]
const FINISHES: Array[Dictionary] = [
	# Black: deep lacquer. The mirror and a grey lift at the silhouette keep it apart from a dark wall.
	{"armor_color": Color(0.040, 0.042, 0.050), "plate_color": Color(0.020, 0.021, 0.026), "edge_color": Color(0.46, 0.49, 0.56),
		"mech_color": Color(0.016, 0.016, 0.018), "line_color": Color(0.11, 0.115, 0.13), "steel_color": Color(0.24, 0.25, 0.27),
		"armor_metal": 0.25, "armor_rough": 0.16, "plate_rough": 0.20, "coat": 0.60, "edge_gain": 0.85, "rim_gain": 0.14,
		"paint_gloss": 0.8, "lift": 0.45, "sheen": 1.0, "sheen_shade": 0.0, "glaze": 0.0, "mirror": 1.6},
	# White: gloss enamel over dark joints. It mirrors the ground darker, which holds its shape on pale concrete.
	{"armor_color": Color(0.70, 0.72, 0.75), "plate_color": Color(0.50, 0.53, 0.58), "edge_color": Color(0.92, 0.94, 0.98),
		"mech_color": Color(0.018, 0.019, 0.023), "line_color": Color(0.012, 0.013, 0.017), "steel_color": Color(0.22, 0.24, 0.28),
		"armor_metal": 0.08, "armor_rough": 0.14, "plate_rough": 0.18, "coat": 0.60, "edge_gain": 0.7, "rim_gain": 0.0,
		"paint_gloss": 0.85, "lift": 0.0, "sheen": 0.85, "sheen_shade": 0.30, "glaze": 0.22, "mirror": 0.9},
]
## Whole sets for tools that show a slot on its own: slot 0 in black, slot 1 in white.
static var SETS: Array[Dictionary] = [of(0, 0), of(1, 1)]
## Heart of a booster flame, per set. Its outside is flame_color.
const FLAME_CORES: Array[Color] = [Color(1.0, 0.82, 0.55), Color(0.70, 0.90, 1.0)]


## The index of a setting value; anything unknown is black.
static func armour_index(label: String) -> int:
	return maxi(0, ARMOURS.find(label))


## Every colour parameter of this player.
static func of(slot: int, armour: int) -> Dictionary:
	return LIGHTS[clampi(slot, 0, 1)].merged(FINISHES[clampi(armour, 0, 1)])


## Sets every colour the material's shader has.
static func paint(material: ShaderMaterial, slot: int, armour := 0) -> void:
	var colors := of(slot, armour)
	for label: String in colors:
		material.set_shader_parameter(label, colors[label])
