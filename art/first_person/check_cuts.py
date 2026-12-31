"""Real final meshes of both hands against the real rifle, every grip: which pieces cut in, and how deep."""
import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, HERE + "/../cyborg"]
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
import hands, kit, rifle
kit.reset()
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
CI = C.inverted()
FINGERS = ["Index", "Middle", "Ring", "Little", "Thumb"]
LENGTHS = [(0.032, 0.024), (0.039, 0.026), (0.035, 0.024), (0.029, 0.019), (0.027, 0.024)]
KNUCKLES = [(-0.0341, 0.068, 0.0), (-0.0121, 0.069, 0.0), (0.0121, 0.068, 0.0), (0.0341, 0.060, 0.0), (-0.0352, 0.024, -0.002)]
SPLAY = {"R": [0.28, 0.036, -0.045, -0.11, 1.09], "L": [-0.12, -0.036, 0.045, 0.11, -0.79]}
GRIPS = {"TRIGGER": ("R", ("Body", "Magazine")), "HIP_GRIP": ("L", ("Body", "Magazine", "Handle")), "HANDGUARD": ("L", ("Body", "Magazine", "Handle")), "MAGAZINE": ("L", ("Body", "Magazine")), "HANDLE": ("L", ("Body", "Handle"))}
RAY = Vector((0.237, 0.531, 0.813)).normalized()


def geo(o):
    return [Vector(v.co) for v in o.data.vertices], [list(f.vertices) for f in o.data.polygons]


gun = {n: [geo(o) for o in obs] for n, obs in rifle.build().items()}
trees = {n: [(BVHTree.FromPolygons(v, f), v) for v, f in g] for n, g in gun.items()}


def depth(q, parts):
    worst = 0.0
    for p in parts:
        for t, v in trees[p]:
            near = t.find_nearest(q, 0.03)
            if near[0] is None:
                continue
            n, at = 0, q.copy()
            while n < 40:
                hit = t.ray_cast(at, RAY)
                if hit[0] is None:
                    break
                n += 1
                at = hit[0] + RAY * 1e-6
            if n % 2:
                worst = max(worst, near[3])
    return worst


for kind in ("heavy", "climber"):
    src = {k: [geo(o) for o in v] for k, v in hands.make(kind == "heavy").items()}
    for name, (side, parts) in GRIPS.items():
        d = json.load(open(f"{HERE}/grips/{name}.json"))
        splay = list(SPLAY[side])
        splay[4] = d["splay"] if side == "R" else splay[4]
        s = 1 if side == "R" else -1
        base = C @ Matrix(d["wrist"]) @ CI
        mats = {side + "Palm": base}
        for i, f in enumerate(FINGERS):
            c = d["curls"][i]
            x, y, z = KNUCKLES[i]
            m = base @ C @ Matrix.Translation((x * s, y, z)) @ Matrix.Rotation(splay[i], 4, "Z") @ Matrix.Rotation(-c[0], 4, "X") @ CI
            mats[f"{side}{f}1"] = m
            for k in (1, 2):
                m = m @ C @ Matrix.Translation((0, LENGTHS[i][k - 1], 0)) @ Matrix.Rotation(-c[k], 4, "X") @ CI
                mats[f"{side}{f}{k + 1}"] = m
        out = []
        for part, m in mats.items():
            n, deep, shown = 0, 0.0, set()
            for vs, fs in src[part]:
                vs = [m @ v for v in vs]
                t = BVHTree.FromPolygons(vs, fs)
                for p in parts:
                    for g, _ in trees[p]:
                        h = len(t.overlap(g))
                        n += h
                        if h:
                            shown.add(p)
                if n:
                    deep = max([deep] + [depth(v, parts) for v in vs])
            if n:
                out.append("%s %d pairs %.1f mm %s" % (part, n, deep * 1000, "+".join(sorted(shown))))
        print(kind, name, "; ".join(out) or "no cuts")
