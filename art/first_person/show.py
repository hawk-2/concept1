"""A studio picture of one baked weapon from two angles: blender -b -P show.py -- <name> <out.png>"""
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
name, out = sys.argv[sys.argv.index("--") + 1:][:2]
# The game's paint, by finish code: line, mech, steel, accent, plate, armour. Lifted a little to read on a page.
PAINT = [(0.15, 0.155, 0.17), (0.016, 0.016, 0.018), (0.24, 0.25, 0.27), (0.24, 0.004, 0.006), (0.030, 0.031, 0.036), (0.060, 0.061, 0.070)]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=HERE + "/models/" + name + ".glb")
meshes = [o for o in bpy.data.objects if o.type == "MESH"]


def material():
    m = bpy.data.materials.new("paint")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    end = t.nodes.new("ShaderNodeOutputMaterial")
    b = t.nodes.new("ShaderNodeBsdfPrincipled")
    b.inputs["Metallic"].default_value = 0.55
    b.inputs["Roughness"].default_value = 0.38
    a = t.nodes.new("ShaderNodeVertexColor")
    a.layer_name = meshes[0].data.color_attributes[0].name
    split = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(a.outputs["Color"], split.inputs[0])
    ramp = t.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    stops = ramp.color_ramp.elements
    while len(stops) < len(PAINT):
        stops.new(0.5)
    for i, (stop, colour) in enumerate(zip(stops, PAINT)):
        stop.position = max(0.0, i * 0.2 - 0.1)
        stop.color = (*colour, 1)
    t.links.new(split.outputs[1], ramp.inputs[0])
    edge = t.nodes.new("ShaderNodeMix")
    edge.data_type = "RGBA"
    edge.inputs[7].default_value = (0.50, 0.52, 0.58, 1)
    t.links.new(split.outputs[2], edge.inputs[0])
    t.links.new(ramp.outputs[0], edge.inputs[6])
    t.links.new(edge.outputs[2], b.inputs["Base Color"])
    b.inputs["Emission Color"].default_value = (1.0, 0.03, 0.015, 1)
    glow = t.nodes.new("ShaderNodeMath")
    glow.operation = "MULTIPLY"
    glow.inputs[1].default_value = 1.6
    t.links.new(split.outputs[0], glow.inputs[0])
    t.links.new(glow.outputs[0], b.inputs["Emission Strength"])
    t.links.new(b.outputs[0], end.inputs[0])
    return m


paint = material()
for o in meshes:
    o.data.materials.clear()
    o.data.materials.append(paint)

points = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
low = Vector([min(p[i] for p in points) for i in range(3)])
high = Vector([max(p[i] for p in points) for i in range(3)])
middle, size = (low + high) / 2, (high - low).length

# Two copies, one above the other: flat side, then three quarters from the front and above. +Y is toward the tip.
holders = []
for turn, lift in (((0, 0, 0), 0.30), ((math.radians(-24), math.radians(32), math.radians(-36)), -0.30)):
    holder = bpy.data.objects.new("view", None)
    bpy.context.scene.collection.objects.link(holder)
    holder.rotation_euler = turn
    holder.location = (0, 0, lift * size)
    for o in meshes:
        twin = o.copy()
        bpy.context.scene.collection.objects.link(twin)
        twin.parent = holder
        twin.location = o.location - middle
    holders.append(holder)
for o in meshes:
    bpy.data.objects.remove(o)

s = bpy.context.scene
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
s.collection.objects.link(cam)
cam.data.type, cam.data.ortho_scale = "ORTHO", size * 1.25
cam.location = (-2, 0, 0)
cam.rotation_euler = (math.radians(90), 0, math.radians(-90))
s.camera = cam
for rot, energy, colour in (((50, -40, 0), 3.2, (1.0, 0.92, 0.82)), ((60, -130, 0), 2.0, (0.65, 0.8, 1.0)), ((-30, -90, 0), 0.8, (0.8, 0.85, 0.9))):
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy, sun.data.color, sun.data.angle = energy, colour, 0.3
    sun.rotation_euler = [math.radians(a) for a in rot]
    s.collection.objects.link(sun)
s.world = bpy.data.worlds.new("w")
s.world.use_nodes = True
s.world.node_tree.nodes["Background"].inputs[0].default_value = (0.20, 0.22, 0.26, 1)
s.render.engine, s.cycles.device, s.cycles.samples = "CYCLES", "CPU", 48
s.view_settings.view_transform = "Standard"
s.render.resolution_x, s.render.resolution_y = 1200, 1000
s.render.filepath = out
bpy.ops.render.render(write_still=True)
