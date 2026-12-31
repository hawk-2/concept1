"""Distance to the filled rifle, on a 3 mm grid: positive outside, negative inside, hollows under the shells count as inside.

field(part) -> function from an (n, 3) array in the rifle's Godot axes to metres. Cached in the temp folder until the rifle changes.
"""
import os
import tempfile
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
C = np.array(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)), float)  # Godot to Blender
STEP = 0.003
PARTS = {"Body": ("Body", "Bolt"), "Magazine": ("Magazine",), "Handle": ("Handle",)}


def load(name):
    """An exported model in Godot axes: piece -> (vertices n x 4, faces)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=f"{HERE}/models/{name}.glb")
    out = {}
    for o in set(bpy.data.objects) - before:
        if o.type == "MESH":
            v = np.empty(len(o.data.vertices) * 3)
            o.data.vertices.foreach_get("co", v)
            v = np.c_[v.reshape(-1, 3), np.ones(len(o.data.vertices))] @ np.linalg.inv(C).T
            out[o.name.split(".")[0]] = (v, [tuple(f.vertices) for f in o.data.polygons])
        bpy.data.objects.remove(o)  # the next model uses the same names
    return out


def _bake(pieces):
    points = [Vector(q[:3]) for v, _ in pieces for q in v]
    faces, base = [], 0
    for v, f in pieces:
        faces += [tuple(base + i for i in p) for p in f]
        base += len(v)
    t = BVHTree.FromPolygons(points, faces)
    lo = np.min([p[:] for p in points], 0) - 0.030
    size = np.ceil((np.max([p[:] for p in points], 0) + 0.030 - lo) / STEP).astype(int) + 1
    d = np.empty(size, np.float32)
    front = np.empty(size, bool)
    near = t.find_nearest
    for i in range(size[0]):
        for j in range(size[1]):
            for k in range(size[2]):
                q = Vector((lo[0] + i * STEP, lo[1] + j * STEP, lo[2] + k * STEP))
                at, n, _, r = near(q)
                d[i, j, k], front[i, j, k] = r, (q - at).dot(n) > 0
    # Air is what can be reached from the border without touching a surface.
    free = d > STEP * 0.9
    air = np.zeros_like(free)
    air[0], air[-1], air[:, 0], air[:, -1], air[:, :, 0], air[:, :, -1] = True, True, True, True, True, True
    while True:
        grown = air.copy()
        for axis in range(3):
            for way in (1, -1):
                grown |= np.roll(air, way, axis)
        grown &= free
        grown |= air
        if (grown == air).all():
            break
        air = grown
    # Next to a surface: outside if it faces the point and air is close by.
    close = air.copy()
    for axis in range(3):
        for way in (1, -1):
            close |= np.roll(close, way, axis)
    outside = air | (~free & front & close)
    return lo, np.where(outside, d, -d)


def fields():
    source = HERE + "/models/rifle.glb"
    cache = os.path.join(tempfile.gettempdir(), "fp_field_%d.npz" % int(os.path.getmtime(source)))
    if not os.path.exists(cache):
        gun = load("rifle")
        data = {}
        for name, parts in PARTS.items():
            data[name + "_lo"], data[name] = _bake([gun[p] for p in parts])
        np.savez(cache, **data)
    data = np.load(cache)
    return {n: _sampler(data[n + "_lo"], data[n]) for n in PARTS}


def _sampler(lo, d):
    top = np.array(d.shape) - 1.001

    def at(q):
        g = (np.asarray(q) - lo) / STEP
        out = np.any((g < 0) | (g > top), -1)
        g = np.clip(g, 0, top)
        i = g.astype(int)
        f = g - i
        r = 0.0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1):
                    w = np.abs(1 - a - f[..., 0]) * np.abs(1 - b - f[..., 1]) * np.abs(1 - c - f[..., 2])
                    r = r + w * d[i[..., 0] + a, i[..., 1] + b, i[..., 2] + c]
        return np.where(out, np.maximum(r, 0.03), r)
    return at
