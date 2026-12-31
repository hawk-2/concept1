"""Writes the shapes the solver needs: every rifle piece, and a convex proxy of every hand piece."""
import os, pickle, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, HERE + "/../cyborg"]
import bmesh, bpy
import hands, kit, rifle
from hand import H
kit.reset()


def geo(o):
    return [tuple(v.co) for v in o.data.vertices], [list(f.vertices) for f in o.data.polygons]


def proxy(obs):
    bm = bmesh.new()
    vs = [bm.verts.new(v.co) for o in obs for v in o.data.vertices]
    r = bmesh.ops.convex_hull(bm, input=vs)
    junk = list({g for g in r["geom_interior"] + r["geom_unused"] if isinstance(g, bmesh.types.BMVert)})
    bmesh.ops.delete(bm, geom=junk, context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=0.12, verts=list(bm.verts), edges=list(bm.edges))
    bm.verts.index_update()
    out = [tuple(v.co) for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    return out


data = {"gun": {n: [geo(o) for o in obs] for n, obs in rifle.build().items()}, "tips": hands.TIPS, "size": {(i, k): hands.bone_size(i, k) for i in range(5) for k in range(3)}}
for kind in ("heavy", "climber"):
    src = hands.make(kind == "heavy")
    data[kind] = {k: [geo(o) for o in v] if k.endswith("Palm") else proxy(v) for k, v in src.items() if not k.endswith("Forearm")}
pickle.dump(data, open(tempfile.gettempdir() + "/fp_shapes.pkl", "wb"))
print("cached")
