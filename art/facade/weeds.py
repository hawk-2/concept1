"""Renders eight small plants to one sheet: five scanned weeds and three tufts of dry grass.
blender -b --factory-startup -P art/facade/weeds.py -- <downloads folder> <output folder>"""
import math
import os
import random
import sys

import bpy
import numpy as np
from mathutils import Vector

SRC, OUT = [os.path.abspath(p) for p in sys.argv[sys.argv.index("--") + 1:][:2]]
CELL = 256
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = 24
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = CELL
scene.view_settings.view_transform = "Standard"
scene.render.image_settings.color_mode = "RGBA"
camera = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
camera.data.type = "ORTHO"
scene.collection.objects.link(camera)
scene.camera = camera


def unlit(diffuse, alpha):
	m = bpy.data.materials.new("leaf")
	m.use_nodes = True
	n, l = m.node_tree.nodes, m.node_tree.links
	n.clear()
	out, mix, clear, glow = n.new("ShaderNodeOutputMaterial"), n.new("ShaderNodeMixShader"), n.new("ShaderNodeBsdfTransparent"), n.new("ShaderNodeEmission")
	color, mask = n.new("ShaderNodeTexImage"), n.new("ShaderNodeTexImage")
	color.image = bpy.data.images.load(diffuse)
	mask.image = bpy.data.images.load(alpha)
	mask.image.colorspace_settings.name = "Non-Color"
	l.new(color.outputs[0], glow.inputs[0])
	l.new(mask.outputs[0], mix.inputs[0])
	l.new(clear.outputs[0], mix.inputs[1])
	l.new(glow.outputs[0], mix.inputs[2])
	l.new(mix.outputs[0], out.inputs[0])
	return m


def plants(name):
	before = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=f"{SRC}/facade2-{name}/{name}.gltf")
	m = unlit(f"{SRC}/facade2-{name}/textures/{name}_diff_1k.jpg", f"{SRC}/facade2-{name}/textures/alpha.png")
	found = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
	for o in found:
		o.data.materials.clear()
		o.data.materials.append(m)
		print(name, o.name, tuple(round(x, 3) for x in o.dimensions))
	return found


def tuft(seed, blades, height):
	rng = random.Random(seed)
	verts, faces, tones = [], [], []
	for _ in range(blades):
		x, a, h = rng.gauss(0, 0.022), rng.gauss(0, 0.42), height * rng.uniform(0.45, 1.0)
		w, bend, tone = rng.uniform(0.0012, 0.0024), rng.gauss(0, 0.8), rng.random()
		y = rng.uniform(-0.03, 0.03)
		last = None
		for i in range(8):
			t = i / 7
			ang = a + bend * t * t
			px, pz = x + math.sin(ang) * h * t, math.cos(ang) * h * t
			q = w * (1 - t ** 2)
			verts += [(px - q, y, pz), (px + q, y, pz)]
			if last is not None: faces.append((last, last + 1, last + 3, last + 2)); tones.append((tone, t))
			last = len(verts) - 2
	me = bpy.data.meshes.new("tuft")
	me.from_pydata(verts, [], faces)
	color = me.color_attributes.new("c", "FLOAT_COLOR", "CORNER")
	dry, green = Vector((0.30, 0.235, 0.12)), Vector((0.10, 0.125, 0.045))
	data = []
	for tone, t in tones:
		c = green.lerp(dry, min(1.0, 0.25 + tone * 0.6 + t * 0.35)) * (0.35 + 0.75 * t)
		data += [(*c, 1.0)] * 4
	color.data.foreach_set("color", np.array(data, np.float32).ravel())
	m = bpy.data.materials.new("grass")
	m.use_nodes = True
	n, l = m.node_tree.nodes, m.node_tree.links
	n.clear()
	attr, glow, out = n.new("ShaderNodeVertexColor"), n.new("ShaderNodeEmission"), n.new("ShaderNodeOutputMaterial")
	l.new(attr.outputs[0], glow.inputs[0])
	l.new(glow.outputs[0], out.inputs[0])
	me.materials.append(m)
	o = bpy.data.objects.new("tuft", me)
	scene.collection.objects.link(o)
	return o


def shoot(obj, path):
	for o in bpy.data.objects:
		if o.type == "MESH": o.hide_render = o != obj
	bpy.context.view_layer.update()
	box = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
	low, high = Vector(map(min, zip(*box))), Vector(map(max, zip(*box)))
	mid, size = (low + high) / 2, max(high.x - low.x, high.z - low.z)
	camera.data.ortho_scale = size * 1.04
	camera.location = (mid.x, low.y - 2, low.z + size * 0.51)
	camera.rotation_euler = (math.pi / 2, 0, 0)
	scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	image = bpy.data.images.load(path)
	data = np.array(image.pixels[:], np.float32).reshape(CELL, CELL, 4)
	return data


weeds, nettles, lions = plants("weed_plant_02"), plants("nettle_plant"), plants("dandelion_01")
pick = [int(x) for x in os.environ.get("PICK", "0 2 4 4 3").split()]
subjects = [weeds[pick[0]], weeds[pick[1]], lions[pick[2]], nettles[pick[3]], lions[pick[4]], tuft(1, 46, 0.2), tuft(2, 26, 0.24), tuft(3, 70, 0.15)]
if "all" in sys.argv: subjects = (weeds + nettles + lions)[:32]
rows = (len(subjects) + 3) // 4
sheet = np.zeros((CELL * rows, CELL * 4, 4), np.float32)
for i, o in enumerate(subjects):
	r, c = divmod(i, 4)
	r = rows - 1 - r
	sheet[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = shoot(o, os.path.join(bpy.app.tempdir, "p.png"))
image = bpy.data.images.new("weeds", CELL * 4, CELL * rows, alpha=True)
image.alpha_mode = "STRAIGHT"
image.pixels.foreach_set(sheet.ravel())
image.filepath_raw = os.path.join(OUT, "weeds.png")
image.file_format = "PNG"
image.save()
