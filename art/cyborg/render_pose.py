"""Pictures of posed bodies without a window: blender -b --factory-startup -P render_pose.py -- <dump.json> <out folder> <prefix> [options]

The dump comes from game/player/body/pose_dump.gd or climber_arms/hang_test.gd. The material repeats body.gdshader's
colours, edge light, glow and lift, so what is read off these pictures holds roughly in the game (no engine glow).
Options: view=x,y,z (towards the camera, game axes) scale=m cols=n size=WxH bg=black|concrete|studio lift=v boost=v
"""
import json
import math
import sys

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
data = json.load(open(args[0], encoding="utf-8"))
out, prefix = args[1], args[2]
opt = dict(a.split("=", 1) for a in args[3:])
paint = data["paint"]
view = Vector([float(x) for x in opt.get("view", "0.55,0.12,-1").split(",")]).normalized()
bg = opt.get("bg", "studio")
lift = float(opt.get("lift", paint.get("lift", 0.0)))
boost = float(opt.get("boost", paint.get("glow_boost", 1.0)))
W, H = [int(x) for x in opt.get("size", "480x640").split("x")]


def spot(p):
    return Vector((p[0], -p[2], p[1]))  # game (y up) to Blender (z up)


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
images = {}


def node(tree, kind, **props):
    n = tree.nodes.new(kind)
    for k, v in props.items():
        setattr(n, k, v)
    return n


def math_node(tree, op, a, b=None):
    n = node(tree, "ShaderNodeMath", operation=op)
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            tree.links.new(v, n.inputs[i])
    return n.outputs[0]


def mix(tree, factor, a, b):
    n = node(tree, "ShaderNodeMix", data_type="RGBA")
    for socket, v in ((n.inputs[0], factor), (n.inputs[6], a), (n.inputs[7], b)):
        if isinstance(v, (int, float)):
            socket.default_value = v
        elif isinstance(v, (list, tuple)):
            socket.default_value = (*v, 1)
        else:
            tree.links.new(v, socket)
    return n.outputs[2]


def body_material(light):
    m = bpy.data.materials.new("body")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    end = node(t, "ShaderNodeOutputMaterial")
    bsdf = node(t, "ShaderNodeBsdfPrincipled")
    attr = node(t, "ShaderNodeAttribute", attribute_name="code")
    split = node(t, "ShaderNodeSeparateColor")
    t.links.new(attr.outputs["Vector"], split.inputs[0])
    glow_bit, code, edge = split.outputs
    colour = paint["line_color"]
    for limit, name in ((0.1, "mech_color"), (0.3, "steel_color"), (0.5, "accent_color"), (0.7, "plate_color"), (0.9, "armor_color")):
        colour = mix(t, math_node(t, "GREATER_THAN", code, limit), colour, paint[name])
    colour = mix(t, edge, colour, paint["edge_color"])
    glow = math_node(t, "GREATER_THAN", glow_bit, 0.5)
    lit = math_node(t, "SUBTRACT", 1.0, glow)
    colour = mix(t, glow, colour, (0, 0, 0))
    occlusion, spill = 1.0, 0.0
    if light:
        if light not in images:
            images[light] = bpy.data.images.load(light)
            images[light].colorspace_settings.name = "Non-Color"
        tex = node(t, "ShaderNodeTexImage", image=images[light])
        uv = node(t, "ShaderNodeUVMap", uv_map="uv")
        t.links.new(uv.outputs[0], tex.inputs[0])
        rg = node(t, "ShaderNodeSeparateColor")
        t.links.new(tex.outputs[0], rg.inputs[0])
        occlusion, spill = rg.outputs[0], rg.outputs[1]
    t.links.new(mix(t, occlusion, mix(t, 0.55, colour, (0, 0, 0)), colour) if light else colour, bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = paint["armor_metal"]
    bsdf.inputs["Roughness"].default_value = paint["armor_rough"]
    bsdf.inputs["Coat Weight"].default_value = paint["coat"]
    bsdf.inputs["Coat Roughness"].default_value = 0.22
    geo = node(t, "ShaderNodeNewGeometry")
    dot = node(t, "ShaderNodeVectorMath", operation="DOT_PRODUCT")
    t.links.new(geo.outputs["Normal"], dot.inputs[0])
    t.links.new(geo.outputs["Incoming"], dot.inputs[1])
    turned = math_node(t, "SUBTRACT", 1.0, math_node(t, "ABSOLUTE", dot.outputs["Value"]))
    paint_part = math_node(t, "GREATER_THAN", code, 0.5)
    rim = math_node(t, "MULTIPLY", math_node(t, "MULTIPLY", math_node(t, "POWER", turned, 3.5), math_node(t, "SUBTRACT", 1.0, edge)),
                    math_node(t, "MULTIPLY", paint_part, paint["rim_gain"]))
    red = math_node(t, "ADD", math_node(t, "MULTIPLY", glow, paint["glow_energy"]),
                    math_node(t, "MULTIPLY", lit, math_node(t, "MULTIPLY", math_node(t, "POWER", spill, 2.0), 0.55)) if light else 0.0)
    red = math_node(t, "MULTIPLY", red, boost)
    grey = math_node(t, "MULTIPLY", math_node(t, "MULTIPLY", math_node(t, "POWER", turned, 2.0), lit), lift)
    if light:
        grey = math_node(t, "MULTIPLY", grey, math_node(t, "ADD", 0.5, math_node(t, "MULTIPLY", occlusion, 0.5)))
    total = None
    for amount, tint in ((red, paint["glow_color"]), (rim, paint["edge_color"]), (grey, (0.24, 0.26, 0.30))):
        scaled = node(t, "ShaderNodeVectorMath", operation="SCALE")
        scaled.inputs[0].default_value = tint
        t.links.new(amount, scaled.inputs["Scale"])
        if total is None:
            total = scaled.outputs[0]
        else:
            add = node(t, "ShaderNodeVectorMath", operation="ADD")
            t.links.new(total, add.inputs[0])
            t.links.new(scaled.outputs[0], add.inputs[1])
            total = add.outputs[0]
    t.links.new(total, bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    t.links.new(bsdf.outputs[0], end.inputs[0])
    return m


def flat(colour, glow=0.0):
    m = bpy.data.materials.new("flat")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*colour, 1)
    b.inputs["Roughness"].default_value = 0.8
    b.inputs["Emission Color"].default_value = (*colour, 1)
    b.inputs["Emission Strength"].default_value = glow
    return m


def mesh_object(name, points, faces, material):
    me = bpy.data.meshes.new(name)
    me.from_pydata(points, [], faces)
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    me.materials.append(material)
    return ob


panels = data["panels"]
cols = int(opt.get("cols", min(len(panels), 3)))
rows = math.ceil(len(panels) / cols)
groups = []
materials = {}
for panel in panels:
    group = []
    for part in panel["meshes"]:
        v = part["v"]
        points = [spot(v[i:i + 3]) for i in range(0, len(v), 3)]
        idx = [int(i) for i in part["i"]]
        faces = [(idx[i], idx[i + 2], idx[i + 1]) for i in range(0, len(idx), 3)]
        if part["light"] not in materials:
            materials[part["light"]] = body_material(part["light"])
        ob = mesh_object("body", points, faces, materials[part["light"]])
        me = ob.data
        codes = me.attributes.new("code", "FLOAT_VECTOR", "POINT")
        codes.data.foreach_set("vector", part["c"])
        layer = me.uv_layers.new(name="uv")
        for loop in me.loops:
            u, w = part["uv"][loop.vertex_index * 2], part["uv"][loop.vertex_index * 2 + 1]
            layer.data[loop.index].uv = (u, 1.0 - w)
        n = part["n"]
        for f in me.polygons:
            f.use_smooth = True
        me.normals_split_custom_set_from_vertices([spot(n[i:i + 3]).normalized() for i in range(0, len(n), 3)])
        group.append(ob)
    for box in panel.get("boxes", []):
        lo, hi, kind = Vector(box[0]), Vector(box[1]), box[2]
        corners = [spot((x, y, z)) for x in (lo.x, hi.x) for y in (lo.y, hi.y) for z in (lo.z, hi.z)]
        faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        shade = {"deck": (0.10, 0.10, 0.11), "wall": (0.16, 0.16, 0.17)}[kind]
        group.append(mesh_object(kind, corners, faces, flat(shade)))
    groups.append(group)

scene.render.engine, scene.cycles.device, scene.cycles.samples = "CYCLES", "CPU", int(opt.get("samples", 24))
scene.view_settings.view_transform = "Standard"
scene.world = bpy.data.worlds.new("w")
scene.world.use_nodes = True
back = scene.world.node_tree.nodes["Background"]
# Backdrop and how strong the lights are; a panel may name its own.
BACKDROPS = {"black": ((0.0015, 0.0017, 0.0025), 0.12), "concrete": ((0.42, 0.41, 0.39), 2.6), "studio": ((0.16, 0.17, 0.19), 2.2)}
suns = []
for direction, share, tint in (((-0.4, 0.7, -0.6), 1.0, (1.0, 0.94, 0.86)), ((0.8, 0.3, 0.3), 0.55, (0.7, 0.8, 1.0)), ((0.1, -0.6, -0.8), 0.3, (0.8, 0.85, 0.9))):
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.color, sun.data.angle = tint, 0.3
    suns.append((sun.data, share))
    sun.rotation_euler = spot(direction).to_track_quat("Z", "Y").to_euler()
    scene.collection.objects.link(sun)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
cam.data.type = "ORTHO"
scene.camera = cam
towards = spot(view)
cam.rotation_euler = towards.to_track_quat("Z", "Y").to_euler()

# One sheet: every panel is rendered alone and pasted into its cell.
scene.render.resolution_x, scene.render.resolution_y = W, H
sheet = bpy.data.images.new("sheet", W * cols, H * rows, alpha=True)
pixels = [0.0] * (W * cols * H * rows * 4)
import array
pixels = array.array("f", pixels)
for k, group in enumerate(groups):
    for other in groups:
        for ob in other:
            ob.hide_render = other is not group
    points = [ob.matrix_world @ v.co for ob in group if ob.name.startswith("body") for v in ob.data.vertices]
    lo = Vector([min(p[i] for p in points) for i in range(3)])
    hi = Vector([max(p[i] for p in points) for i in range(3)])
    middle = (lo + hi) / 2
    if "focus" in panels[k]:
        middle = spot(panels[k]["focus"])
    cam.data.ortho_scale = float(opt.get("scale", 2.3))
    colour, sun_energy = BACKDROPS[panels[k].get("bg", bg)]
    back.inputs[0].default_value = (*colour, 1)
    for light, share in suns:
        light.energy = sun_energy * share
    cam.location = middle + towards * 12
    scene.render.filepath = out + "/_cell.png"
    bpy.ops.render.render(write_still=True)
    cell = bpy.data.images.load(out + "/_cell.png")
    got = array.array("f", [0.0]) * (W * H * 4)
    cell.pixels.foreach_get(got)
    bpy.data.images.remove(cell)
    cx, cy = k % cols, rows - 1 - k // cols
    for line in range(H):
        start = ((cy * H + line) * W * cols + cx * W) * 4
        pixels[start:start + W * 4] = got[line * W * 4:(line + 1) * W * 4]
sheet.pixels.foreach_set(pixels)
sheet.filepath_raw, sheet.file_format = out + "/" + prefix + ".png", "PNG"
sheet.save()
import os
os.remove(out + "/_cell.png")
print("SHEET", sheet.filepath_raw, [p["label"] for p in panels])
