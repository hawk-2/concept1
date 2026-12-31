extends RefCounted
## The two colour sets, by player slot. Bodies, back arms, first-person hands and the rifle share them.
## Names are the shader parameters; every colour parameter is `source_color`.

const SETS: Array[Dictionary] = [
	# Slot 0: black and red.
	{"armor_color": Color(0.055, 0.056, 0.064), "plate_color": Color(0.026, 0.0265, 0.031), "accent_color": Color(0.24, 0.002, 0.004),
		"edge_color": Color(0.50, 0.52, 0.58), "mech_color": Color(0.016, 0.016, 0.018), "line_color": Color(0.15, 0.155, 0.17),
		"steel_color": Color(0.24, 0.25, 0.27), "glow_color": Color(1.0, 0.03, 0.015), "flame_color": Color(1.0, 0.20, 0.04),
		"armor_metal": 0.35, "armor_rough": 0.42, "plate_rough": 0.46, "coat": 0.30, "glow_energy": 2.6, "edge_gain": 1.0, "rim_gain": 0.10, "paint_gloss": 0.35},
	# Slot 1: white and blue.
	{"armor_color": Color(0.50, 0.515, 0.55), "plate_color": Color(0.20, 0.215, 0.25), "accent_color": Color(0.0, 0.115, 0.30),
		"edge_color": Color(0.86, 0.88, 0.92), "mech_color": Color(0.022, 0.024, 0.030), "line_color": Color(0.012, 0.013, 0.017),
		"steel_color": Color(0.26, 0.28, 0.32), "glow_color": Color(0.004, 0.11, 1.0), "flame_color": Color(0.06, 0.34, 1.0),
		"armor_metal": 0.15, "armor_rough": 0.42, "plate_rough": 0.44, "coat": 0.25, "glow_energy": 2.4, "edge_gain": 0.8, "rim_gain": 0.0, "paint_gloss": 0.7},
]
## Heart of a booster flame, per set. Its outside is flame_color.
const FLAME_CORES: Array[Color] = [Color(1.0, 0.82, 0.55), Color(0.70, 0.90, 1.0)]


## Sets every colour the material's shader has.
static func paint(material: ShaderMaterial, slot: int) -> void:
	var colors := SETS[clampi(slot, 0, 1)]
	for label: String in colors:
		material.set_shader_parameter(label, colors[label])
