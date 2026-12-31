"""Build and bake: blender -b -P export.py -- rifle|sniper|pistol|knife|heavy|climber [size] [samples] [low]

Writes models/rifle.glb or models/<body>_hand.glb and its light map (R occlusion, G glow on the plates).
Vertex colour as on the bodies: R glow, G finish code, B edge light.
"""
import math
import os
import sys
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__)).replace("\\", "/")
sys.path[:0] = [HERE, HERE + "/../cyborg"]
import bmesh
import bpy
import numpy as np
from mathutils import Matrix

import hands
import kit
import rifle
import weapons

args = sys.argv[sys.argv.index("--") + 1:]
WHAT = args[0]
SIZE = int(args[1]) if len(args) > 1 else 1024
SAMPLES = int(args[2]) if len(args) > 2 else 24
LOW = len(args) > 3 and args[3] == "low"
IS_WEAPON = WHAT in ("rifle", "sniper", "pistol", "knife")
OUT = HERE + "/models/" + WHAT + ("_body" if LOW else "")
CODE = {"armor": (0, 1.0, 0), "plate2": (0, 0.8, 0), "accent": (0, 0.6, 0), "steel": (0, 0.4, 0), "mech": (0, 0.2, 0), "inner": (0, 0.2, 0),
        "groove": (0, 0.0, 0), "edge": (0, 1.0, 1.0), "crease": (0, 1.0, 0.45), "glow": (1, 0.0, 0)}
kit.reset()
if WHAT == "rifle" and not LOW:
    parts = rifle.build()
elif IS_WEAPON:
    parts = weapons.build(WHAT, not LOW)
else:
    parts = {}
    for k, v in hands.make(WHAT == "heavy").items():
        if k[0] == "R":
            parts[k] = v
        else:
            for o in v:
                bpy.data.objects.remove(o)
made = {}


def crisp(ob):
    """Flat facets, soft chamfers: folds without a chamfer get a hard edge."""
    kit.soften(ob)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    lit = {kit.SLOTS.index("edge"), kit.SLOTS.index("crease")}
    for e in bm.edges:
        if len(e.link_faces) == 2 and not lit & {f.material_index for f in e.link_faces}:
            n = max(len(f.verts) for f in e.link_faces)
            shell = kit.SLOTS[e.link_faces[0].material_index] in ("armor", "plate2", "accent")
            if math.degrees(e.calc_face_angle(0.0)) > (7 if shell else 48):
                e.smooth = False
    bm.to_mesh(ob.data)
    bm.free()


for name, obs in parts.items():
    for o in obs:
        kit.drop_inner(o)
        # Which piece of the draw animation each face belongs to; see game/combat/weapons/assembly.gd.
        piece = o.data.attributes.get("draw") or o.data.attributes.new("draw", "INT", "FACE")
        piece.data.foreach_set("value", [0 if LOW else int(o.get("draw", 0))] * len(o.data.polygons))
    made[name] = kit.join(obs, name)
for name, ob in made.items():
    me = ob.data
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    values = np.zeros((len(me.loops), 4), dtype=np.float32)
    for f in me.polygons:
        # Alpha carries the draw piece: 1 - piece / 32.
        piece = me.attributes["draw"].data[f.index].value
        values[f.loop_start:f.loop_start + f.loop_total] = (*CODE[kit.SLOTS[f.material_index]], 1.0 - piece / 32.0)
    layer.data.foreach_set("color", values.ravel())
    me.color_attributes.active_color = layer
    me.color_attributes.render_color_index = 0
    crisp(ob)
triangles = {n: kit.triangles(o) for n, o in made.items()}
total_triangles = sum(triangles.values())
print("TRIANGLES", WHAT, total_triangles * (1 if IS_WEAPON else 2))
if LOW and total_triangles >= 1500:
    raise ValueError(f"{WHAT} body mesh exceeds its triangle budget: {total_triangles}")


def clean(a):
    """Median over 3 x 3, then a small blur; empty texels stay out of it."""
    def near(b):
        n = np.stack([np.roll(b, (y, x), (0, 1)) for y in range(-1, 2) for x in range(-1, 2)])
        n[n <= 0.0] = np.nan
        return n
    import warnings
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return np.nan_to_num(np.nanmean(near(np.nan_to_num(np.nanmedian(near(a), axis=0))), axis=0))


# ---------------- one atlas ----------------
copies = []
for i, (name, o) in enumerate(made.items()):
    attr = o.data.attributes.new("piece", "INT", "FACE")
    attr.data.foreach_set("value", [i] * len(o.data.polygons))
    c = bpy.data.objects.new("bake", o.data.copy())
    bpy.context.scene.collection.objects.link(c)
    c.matrix_world = Matrix.Translation((0 if IS_WEAPON else i, 0, 0))
    copies.append(c)
    o.data.attributes.remove(o.data.attributes["piece"])
bpy.context.view_layer.update()
atlas = kit.join(copies, "atlas")
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.0)
bpy.ops.uv.select_all(action="SELECT")
bpy.ops.uv.pack_islands(rotate=True, margin_method="FRACTION", margin=0.0012)
bpy.ops.object.mode_set(mode="OBJECT")
uv = np.empty(len(atlas.data.loops) * 2, dtype=np.float32)
atlas.data.uv_layers[0].data.foreach_get("uv", uv)
uv = uv.reshape(-1, 2)
piece = np.empty(len(atlas.data.polygons), dtype=np.int32)
atlas.data.attributes["piece"].data.foreach_get("value", piece)
total = np.empty(len(atlas.data.polygons), dtype=np.int32)
atlas.data.polygons.foreach_get("loop_total", total)
of_loop = np.repeat(piece, total)
for i, o in enumerate(made.values()):
    own = uv[of_loop == i]
    assert len(own) == len(o.data.loops), o.name
    o.data.uv_layers.new(name="UVMap").data.foreach_set("uv", own.ravel())

s = bpy.context.scene
s.render.engine, s.cycles.device, s.cycles.samples = "CYCLES", "CPU", SAMPLES
s.render.bake.margin = 5
for o in made.values():
    o.hide_render = True
s.world = bpy.data.worlds.new("w")
s.world.light_settings.distance = 0.035
s.world.use_nodes = True
s.world.node_tree.nodes["Background"].inputs[1].default_value = 0.0
maps = []
for channel in ("AO", "DIFFUSE"):
    im = bpy.data.images.new(channel, SIZE, SIZE, alpha=False, float_buffer=True)
    im.colorspace_settings.name = "Non-Color"
    for k, m in kit.MATS.items():
        m.use_nodes = True
        t = m.node_tree
        t.nodes.clear()
        end = t.nodes.new("ShaderNodeOutputMaterial")
        if channel == "DIFFUSE" and k == "glow":
            b = t.nodes.new("ShaderNodeEmission")
            b.inputs[1].default_value = 5.0
        else:
            b = t.nodes.new("ShaderNodeBsdfDiffuse")
        t.links.new(b.outputs[0], end.inputs[0])
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = im
        t.nodes.active = n
    bpy.ops.object.bake(type=channel, **({"pass_filter": {"DIRECT"}} if channel == "DIFFUSE" else {}))
    maps.append(clean(np.array(im.pixels[:], dtype=np.float32).reshape(SIZE, SIZE, 4)[..., 0]))
im = bpy.data.images.new("light", SIZE, SIZE, alpha=False)
im.colorspace_settings.name = "Non-Color"
px = np.zeros((SIZE, SIZE, 4), dtype=np.float32)
px[..., 0], px[..., 1], px[..., 3] = maps[0], np.clip(maps[1], 0, 1), 1
im.pixels = px.ravel()
im.filepath_raw, im.file_format = OUT + "_light.png", "PNG"
im.save()
bpy.data.objects.remove(atlas)

# ---------------- save ----------------
ready = list(made.values())
if not IS_WEAPON:
    for name, o in list(made.items()):
        for mod in list(o.modifiers):
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=mod.name)
        # The left hand is the mirror image and shares the light map.
        twin = o.copy()
        twin.data = o.data.copy()
        twin.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
        twin.data.flip_normals()
        twin.name = twin.data.name = "L" + name[1:]
        s.collection.objects.link(twin)
        ready.append(twin)
bpy.ops.object.select_all(action="DESELECT")
for o in ready:
    o.data.materials.clear()
    o.hide_render = False
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT + (".glb" if IS_WEAPON else "_hand.glb"), export_format="GLB", use_selection=True, export_materials="NONE",
                          export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                          export_active_vertex_color_when_no_material=True, export_tangents=False)
print("SAVED", WHAT, triangles)
