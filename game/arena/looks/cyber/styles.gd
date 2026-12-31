extends RefCounted
## The city's looks: "dusk", "concrete" (overcast) and "grid" (night).
## They change colours, shaders and the baked ground
## shade only: the meshes and draw calls are the same in all of them.
## `inks` follow Layout.Finish: casing, turret, exhaust, bridge, teal, amber, chassis, glass.
## `shade` is the ground contact: falloff from, to, darkest value, value under decks (1 = none).

const SETS := {
	"dusk": {
		"walls": preload("metal.gdshader"),
		"ground": preload("plaza.gdshader"),
		"ground_set": {},
		"sky": preload("dusk.gdshader"),
		"sky_set": {},
		"inks": [],
		"ambient": Color(0.48, 0.66, 0.73), "ambient_energy": 0.64,
		"fog": Color(0.145, 0.210, 0.273), "fog_density": 0.76, "fog_begin": 40.0, "fog_end": 180.0, "fog_curve": 1.26,
		"sun_turn": Vector3(-18, -124, 0), "sun": Color(1.0, 0.82, 0.65), "sun_energy": 1.08,
		"trim": Color(0.13, 0.19, 0.23), "beacon": Color(0.22, 0.64, 0.52), "skyline": Color(0.085, 0.128, 0.170),
		"shade": [0.05, 2.35, 0.0, 1.0],
	},
	"concrete": {
		"walls": preload("concrete.gdshader"),
		"ground": preload("paving.gdshader"),
		"ground_set": {"base": Vector3(0.23, 0.232, 0.232), "line_ink": Vector3(0.36, 0.36, 0.355),
			"seam_dark": 0.45, "stain": 0.42, "dash": 0.0, "glow": 0.0,
			"contact_dark": 0.30, "open_light": 1.08},
		"sky": preload("sky.gdshader"),
		"sky_set": {"horizon": Vector3(0.62, 0.65, 0.67), "zenith": Vector3(0.36, 0.40, 0.45),
			"cloud": 0.10, "stars": 0.0, "sun_disc": Vector3.ZERO},
		"inks": [Color(0.267, 0.268, 0.267), Color(0.318, 0.320, 0.318), Color(0.189, 0.193, 0.194), Color(0.232, 0.234, 0.232),
			Color(0.292, 0.297, 0.297), Color(0.344, 0.342, 0.335), Color(0.163, 0.167, 0.170), Color(0.215, 0.225, 0.237)],
		"ambient": Color(0.80, 0.83, 0.86), "ambient_energy": 0.90,
		"fog": Color(0.66, 0.69, 0.71), "fog_density": 0.70, "fog_begin": 35.0, "fog_end": 180.0, "fog_curve": 1.2,
		"sun_turn": Vector3(-62, -124, 0), "sun": Color(0.94, 0.96, 1.0), "sun_energy": 0.85,
		"trim": Color(0.36, 0.37, 0.37), "beacon": Color(0.16, 0.17, 0.18), "skyline": Color(0.55, 0.58, 0.61),
		"shade": [0.02, 0.7, 0.0, 0.40],
	},
	"grid": {
		"walls": preload("grid.gdshader"),
		"ground": preload("paving.gdshader"),
		"ground_set": {"base": Vector3(0.085, 0.105, 0.185), "line_ink": Vector3(0.05, 0.62, 0.85),
			"seam_dark": -1.6, "stain": 0.25, "dash": 0.0, "glow": 1.0,
			"contact_dark": 0.75, "open_light": 1.20},
		"sky": preload("sky.gdshader"),
		"sky_set": {"horizon": Vector3(0.30, 0.17, 0.46), "zenith": Vector3(0.004, 0.005, 0.022),
			"cloud": 0.0, "stars": 1.0, "sun_disc": Vector3.ZERO},
		"inks": [Color(0.022, 0.024, 0.038), Color(0.030, 0.030, 0.048), Color(0.018, 0.018, 0.030), Color(0.026, 0.028, 0.044),
			Color(0.016, 0.026, 0.038), Color(0.030, 0.020, 0.038), Color(0.013, 0.014, 0.024), Color(0.018, 0.028, 0.052)],
		"ambient": Color(0.55, 0.60, 0.95), "ambient_energy": 0.60,
		"fog": Color(0.36, 0.25, 0.55), "fog_density": 0.80, "fog_begin": 6.0, "fog_end": 130.0, "fog_curve": 1.0,
		"sun_turn": Vector3(-35, -124, 0), "sun": Color(0.66, 0.74, 1.0), "sun_energy": 0.70,
		"trim": Color(0.035, 0.040, 0.075), "beacon": Color(0.95, 0.10, 0.80), "skyline": Color(0.10, 0.07, 0.20),
		"shade": [0.05, 1.2, 0.35, 1.0],
	},
}
