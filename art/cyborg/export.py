"""Build one body and export it: blender -b --factory-startup -t 3 -P art/cyborg/export.py -- <heavy|climber>

Writes models/c4_<kind>.glb, c4_<kind>_light.png (R occlusion, G glow falling on the plates),
c4_<kind>_hand.glb (separate palm, forearm and finger bones, named as in game/combat/hands).
"""
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)
sys.path.insert(0, os.path.join(ROOT, "..", "first_person"))
sys.dont_write_bytecode = True  # the caches are tracked
import body
import hand
import hands
import kit
import plated

KIND = sys.argv[sys.argv.index("--") + 1]
HEAVY = KIND == "heavy"
BAKE = "nobake" not in sys.argv
# "plated" builds the deeper set into models/plated/ and leaves the first set alone.
PLATED = "plated" in sys.argv
MODELS = os.path.join(ROOT, "models", "plated") if PLATED else os.path.join(ROOT, "models")
os.makedirs(MODELS, exist_ok=True)
OUT = os.path.join(MODELS, "c4_" + KIND)
DRAFT = "draft" in sys.argv
SIZE = 512 if DRAFT else 1024
# Vertex colour: R glow, G finish code, B edge light.
CODE = {"armor": (0, 1.0, 0), "plate2": (0, 0.8, 0), "accent": (0, 0.6, 0), "steel": (0, 0.4, 0), "mech": (0, 0.2, 0), "inner": (0, 0.2, 0),
        "groove": (0, 0.0, 0), "edge": (0, 1.0, 1.0), "crease": (0, 1.0, 0.45), "glow": (1, 0.0, 0)}


def paint(ob):
    me = ob.data
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    values = np.zeros((len(me.loops), 4), dtype=np.float32)
    for f in me.polygons:
        values[f.loop_start:f.loop_start + f.loop_total] = (*CODE[kit.SLOTS[f.material_index]], 1.0)
    layer.data.foreach_set("color", values.ravel())
    me.color_attributes.active_color = layer
    me.color_attributes.render_color_index = 0


def shell_of(p):
    """Low-poly hulls round the larger pieces, for the outline."""
    out = []
    dirs = [Vector(d).normalized() for d in [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)] if abs(d[0]) + abs(d[1]) + abs(d[2]) != 2]
    for o in p.objects:
        co = [v.co.copy() for v in o.data.vertices]
        size = sorted(max(c[i] for c in co) - min(c[i] for c in co) for i in range(3))
        if size[2] < 0.12 or size[1] < 0.075 or kit.SLOTS[max(set(f.material_index for f in o.data.polygons), key=[f.material_index for f in o.data.polygons].count)] == "glow":
            continue
        out.append([max(co, key=lambda c: c.dot(d)) for d in dirs])
    return out


kit.reset()
body.build(HEAVY)
P = kit.PARTS

# The hand sources, fine for first person and light for the body. The plated body wears the very
# hands and forearms the first-person view draws.
fine = hand.make_sources(HEAVY, True)
if PLATED:
    # The same shapes without the chamfers too fine to see on another player, which halves the fingers.
    bevel = kit._bevel
    kit._bevel = lambda bm, width, *a, **k: bevel(bm, width, *a, **k) if width >= 0.0012 else None
    light = hands.make(HEAVY)
    kit._bevel = bevel
else:
    light = hand.make_sources(HEAVY, False)
P["ForearmR"].objects = light["RForearm"]
for o in light["RForearm"]:
    o.data.transform(hand.to_limb("R", hand.FOREARM))


def grown(objects, side):
    for o in objects:
        o.data.transform(hand.to_limb(side))
    return objects


# The only hand part ever shown is the right one, closed round the knife.
P["HandR"].objects = grown(hand.hand_objects(light, "R", hand.KNIFE), "R")
grip = {"R": grown(hand.hand_objects(light, "R", hand.TRIGGER), "R"), "L": grown(hand.hand_objects(light, "L", hand.GUARD), "L")}
for k, v in light.items():
    if k != "RForearm":
        for o in v:
            bpy.data.objects.remove(o)
if PLATED:
    plated.apply(P, HEAVY)
kit.mirror_parts()
for side in "RL":
    q = kit.part("Grip" + side, "Hand" + side, (0, 0, 0))
    q.objects = grip[side]

shells = {}
for name, p in P.items():
    if name.startswith("Grip"):
        continue
    if name.startswith("Hand"):
        co = [v.co.copy() for o in p.objects for v in o.data.vertices]
        shells[name] = [[c for c in co if c.length < 0.085], [c for c in co if c.length > 0.07]]
    else:
        shells[name] = p.shells or shell_of(p)
obs = kit.assemble()
tris = {n: kit.triangles(o) for n, o in obs.items()}
count = sum(t for n, t in tris.items() if not n.startswith("Grip"))
world = [o.matrix_world @ v.co for n, o in obs.items() if o.type == "MESH" for v in o.data.vertices]
top, low, wide = max(c.z for c in world), min(c.z for c in world), 2 * max(c.x for c in world)
print({n: t for n, t in tris.items() if not n.endswith("L") and t})
print("TRIANGLES", KIND, count, "top %.3f low %.3f width %.3f" % (top, low, wide))
for n, o in obs.items():
    if o.type == "MESH":
        paint(o)
        kit.soften(o)

def clean(a):
    """Median over 5 x 5, then a small blur; empty texels between the islands stay out of it."""
    n = np.stack([np.roll(a, (y, x), (0, 1)) for y in range(-2, 3) for x in range(-2, 3)])
    n[n <= 0.0] = np.nan
    with np.errstate(all="ignore"):
        import warnings
        warnings.simplefilter("ignore")
        m = np.nan_to_num(np.nanmedian(n, axis=0))
        n = np.stack([np.roll(m, (y, x), (0, 1)) for y in range(-2, 3) for x in range(-2, 3)])
        n[n <= 0.0] = np.nan
        return np.nan_to_num(np.nanmean(n, axis=0))


# ---------------- one light map per body ----------------
meshed = [o for o in obs.values() if o.type == "MESH"]
if BAKE:
    copies = []
    for i, o in enumerate(meshed):
        me = o.data
        attr = me.attributes.new("piece", "INT", "FACE")
        attr.data.foreach_set("value", [i] * len(me.polygons))
        c = bpy.data.objects.new("bake", me.copy())
        bpy.context.scene.collection.objects.link(c)
        # Moving parts and the spare hands bake on their own.
        away = o.name.startswith(("Booster", "Carriage", "Grip", "Hand"))
        c.matrix_world = Matrix.Translation(((3.0 + i) if away else 0, 0, 0)) @ o.matrix_world
        copies.append(c)
        me.attributes.remove(me.attributes["piece"])
    bpy.context.view_layer.update()
    atlas = kit.join(copies, "atlas")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.0)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="FRACTION", margin=0.0014)
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = np.empty(len(atlas.data.loops) * 2, dtype=np.float32)
    atlas.data.uv_layers[0].data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    piece = np.empty(len(atlas.data.polygons), dtype=np.int32)
    atlas.data.attributes["piece"].data.foreach_get("value", piece)
    total = np.empty(len(atlas.data.polygons), dtype=np.int32)
    atlas.data.polygons.foreach_get("loop_total", total)
    of_loop = np.repeat(piece, total)
    for i, o in enumerate(meshed):
        own = uv[of_loop == i]
        assert len(own) == len(o.data.loops), o.name
        layer = o.data.uv_layers.new(name="UVMap")
        layer.data.foreach_set("uv", own.ravel())

    s = bpy.context.scene
    s.render.engine, s.cycles.device, s.cycles.samples = "CYCLES", "CPU", 8 if DRAFT else 28
    s.render.bake.margin = 4
    for o in meshed:
        o.hide_render = True
    s.world = bpy.data.worlds.new("w")
    s.world.light_settings.distance = 0.10
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[1].default_value = 0.0
    images = []
    for channel in ("AO", "DIFFUSE"):
        im = bpy.data.images.new(channel, SIZE, SIZE, alpha=False, float_buffer=True)
        im.colorspace_settings.name = "Non-Color"
        for k, m in kit.MATS.items():
            m.use_nodes = True
            t = m.node_tree
            t.nodes.clear()
            out = t.nodes.new("ShaderNodeOutputMaterial")
            if channel == "DIFFUSE" and k == "glow":
                b = t.nodes.new("ShaderNodeEmission")
                b.inputs[1].default_value = 6.0
            else:
                b = t.nodes.new("ShaderNodeBsdfDiffuse")
            t.links.new(b.outputs[0], out.inputs[0])
            n = t.nodes.new("ShaderNodeTexImage")
            n.image = im
            t.nodes.active = n
        kw = {"pass_filter": {"DIRECT"}} if channel == "DIFFUSE" else {}
        bpy.ops.object.bake(type=channel, **kw)
        a = np.array(im.pixels[:], dtype=np.float32).reshape(SIZE, SIZE, 4)[..., 0]
        images.append(clean(a))
        print("BAKED", channel, float(a.mean()), flush=True)
    im = bpy.data.images.new("light", SIZE, SIZE, alpha=False)
    im.colorspace_settings.name = "Non-Color"
    px = np.ones((SIZE, SIZE, 4), dtype=np.float32)
    px[..., 0], px[..., 1], px[..., 2] = images[0], np.clip(images[1], 0, 1), 0
    im.pixels = px.ravel()
    im.filepath_raw, im.file_format = OUT + "_light.png", "PNG"
    im.save()
    bpy.data.objects.remove(atlas)

# ---------------- outline shells ----------------
shell_count = 0
for name, groups in shells.items():
    bm = bmesh.new()
    for pts in groups:
        one = bmesh.new()
        vs = [one.verts.new(c) for c in pts]
        r = bmesh.ops.convex_hull(one, input=vs)
        junk = list({g for g in r["geom_interior"] + r["geom_unused"] if isinstance(g, bmesh.types.BMVert)})
        bmesh.ops.delete(one, geom=junk, context="VERTS")
        if name.startswith("Hand"):
            bmesh.ops.remove_doubles(one, verts=list(one.verts), dist=0.022)
        tmp = bpy.data.meshes.new("t")
        one.to_mesh(tmp)
        one.free()
        bm.from_mesh(tmp)
    if not bm.verts:
        continue
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name + "_shell")
    if P[name].absolute:
        bm.transform(Matrix.Translation(-kit.P(kit.world_pivot(P[name]))))
    bm.to_mesh(me)
    bm.free()
    me.shade_smooth()
    shell_count += len(me.polygons)
    ob = bpy.data.objects.new(name + "_shell", me)
    bpy.context.scene.collection.objects.link(ob)
    ob.parent = obs[name]
print("SHELL", shell_count)


def save(objects, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        if o.type == "MESH" and not o.name.endswith("_shell"):
            o.data.materials.clear()
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_materials="NONE", export_apply=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True, export_tangents=False)


keep = [o for o in bpy.context.scene.objects if o.name in obs or o.name.endswith("_shell")]
fine_objects, fine_tris = [], 0
for name, pieces in fine.items():
    for o in pieces:
        kit.drop_inner(o)
    j = kit.join(pieces, name)
    paint(j)
    kit.soften(j)
    fine_objects.append(j)
    if name[0] == "R":
        fine_tris += kit.triangles(j)
save(keep, OUT + ".glb")
if not PLATED:  # the first-person hands stay as they are
    save(fine_objects, OUT + "_hand.glb")
json.dump({"triangles": count, "shell": shell_count, "hand": fine_tris, "top": top, "low": low, "width": wide,
           "parts": len([o for o in meshed if not o.name.startswith("Grip")])}, open(OUT + ".json", "w"))
print("SAVED", KIND, "first-person hand and forearm", fine_tris)
