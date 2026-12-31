"""Packs the scanned CC0 sets into three 7 x 2 sheets that Godot imports as texture arrays.
blender -b --factory-startup -P art/facade/textures.py -- <downloads folder> <output folder>"""
import os
import sys

import bpy
import numpy as np

SRC, OUT = [os.path.abspath(p) for p in sys.argv[sys.argv.index("--") + 1:]]
S = 2048
COLS, ROWS = 7, 2
KIT = "facade-modular_factory_facade/textures/modular_factory_facade_%s"
ph = lambda n: [f"facade-{n}/color.jpg", f"facade-{n}/normal.jpg", f"facade-{n}/arm.jpg", f"facade-{n}/height.jpg"]
old = lambda n: [f"ruin2-{n}/Diffuse.jpg", f"ruin2-{n}/nor_gl.jpg", f"ruin2-{n}/arm.jpg", f"ruin2-{n}/Displacement.jpg"]
kit = lambda n, h=None: [KIT % f"{n}_diff_2k.jpg", KIT % f"{n}_nor_gl_2k.jpg", KIT % f"{n}_arm_2k.jpg", h]
# Order must match the layer numbers in facade_kit.py.
LAYERS = [kit("brick", KIT % "brick_disp_2k.jpg"), ph("medieval_red_brick"), kit("trim_01"), ph("plastered_wall_04"),
	ph("worn_corrugated_iron"), ph("weathered_plank_siding"), kit("garage"), kit("windows"),
	kit("doors"), old("concrete_debris"), old("rust_coarse_01"), ["facade2-tarred_gravel/" + n for n in ("color.jpg", "normal.jpg", "arm.jpg", "height.jpg")],
	ph("concrete_wall_008"), ph("worn_brick_wall")]


def load(path, size=S):
	image = bpy.data.images.load(os.path.join(SRC, path))
	image.colorspace_settings.name = "Non-Color"
	if tuple(image.size) != (size, size):
		image.scale(size, size)
	data = np.empty(size * size * 4, np.float32)
	image.pixels.foreach_get(data)
	bpy.data.images.remove(image)
	return data.reshape(size, size, 4)[::-1, :, :3]


def save(name, layers):
	S = len(layers[0])
	sheet = np.ones((S * ROWS, S * COLS, 4), np.float32)
	for i, data in enumerate(layers):
		r, c = divmod(i, COLS)
		sheet[r * S:(r + 1) * S, c * S:(c + 1) * S, :3] = data
	image = bpy.data.images.new(name, S * COLS, S * ROWS)
	image.colorspace_settings.name = "Non-Color"
	image.pixels.foreach_set(sheet[::-1].ravel())
	image.filepath_raw = os.path.join(OUT, name)
	image.file_format = "JPEG"
	bpy.context.scene.render.image_settings.quality = 93
	image.save(quality=93)


which = os.environ.get("SHEET", "color normal arm").split()
if "color" in which:
	save("facade_color.jpg", [load(l[0]) for l in LAYERS])
if "arm" in which:
	save("facade_arm.jpg", [load(l[2], S // 2) for l in LAYERS])
if "normal" in which: # Height travels in blue; the shader rebuilds the z of the normal.
	out = []
	for l in LAYERS:
		n = load(l[1]).copy()
		if l[3]:
			h = load(l[3])[..., 0]
			low, high = np.percentile(h[::7, ::7], (1, 99))
			n[..., 2] = np.clip((h - low) / max(high - low, 1e-4), 0, 1)
		else:
			n[..., 2] = 0.5
		out.append(n)
	save("facade_normal.jpg", out)
