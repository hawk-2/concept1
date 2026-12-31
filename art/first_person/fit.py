"""Closes one hand on the weapon: wrist and curls where the pads rest on the surface and nothing cuts in.

blender -P fit_cache.py, then blender -P fit.py -- POSE [seconds] [seed]
"""
import json
import math
import os
import tempfile
import pickle
import random
import sys
import time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, HERE + "/../cyborg"]
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

args = sys.argv[sys.argv.index("--") + 1:]
NAME, LIMIT = args[0], float(args[1]) if len(args) > 1 else 45.0
random.seed(int(args[2]) if len(args) > 2 else 1)
DATA = pickle.load(open(tempfile.gettempdir() + "/fp_shapes.pkl", "rb"))
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))  # Godot to Blender
CI = C.inverted()
FINGERS = ["Index", "Middle", "Ring", "Little", "Thumb"]
LENGTHS = [(0.032, 0.024), (0.039, 0.026), (0.035, 0.024), (0.029, 0.019), (0.027, 0.024)]
KNUCKLES = [(-0.0341, 0.068, 0.0), (-0.0121, 0.069, 0.0), (0.0121, 0.068, 0.0), (0.0341, 0.060, 0.0), (-0.0352, 0.024, -0.002)]
SPLAY = {"R": [0.28, 0.036, -0.045, -0.11, 1.09], "L": [-0.12, -0.036, 0.045, 0.11, -0.79]}


def wrist(y, d, at):
    y = Vector(y).normalized()
    z = Vector(d)
    z = (z - y * z.dot(y)).normalized()
    return Matrix.Translation(at) @ Matrix((y.cross(z), y, z)).transposed().to_4x4()


# side, wrist, curls to stay near, parts, weight of each finger's contact, special targets (finger, bone, godot point)
POSES = {
    "TRIGGER": ("R", wrist((0, -0.30, -0.954), (1, 0, 0), (0.033, -0.068, 0.171)), [(0.30, 0.60, 0.60), (0.75, 1.20, 0.90), (0.75, 1.20, 0.90), (0.75, 1.20, 0.90), (0.38, 0.70, 0.50)], ("Body",), (0, 1, 1, 1, 1), [(0, 2, (0.0, -0.0530, 0.0345))]),
    "HIP_GRIP": ("L", wrist((0.60, 0.12, -0.79), (-0.76, -0.62, -0.20), (-0.060, -0.036, -0.176)), [(0.25, 0.70, 0.45), (0.40, 0.90, 0.55), (0.55, 1.00, 0.65), (0.70, 1.05, 0.65), (0.20, 0.35, 0.35)], ("Body",), (1, 1, 1, 1, 1), [(4, 2, (-0.0235, 0.0290, -0.2300))]),
    "HANDGUARD": ("L", wrist((0.96, 0.15, -0.22), (0, -1, 0), (-0.059, -0.060, -0.257)), [(0.48, 1.1, 0.50), (0.49, 1.1, 0.53), (0.49, 1.1, 0.57), (0.53, 1.1, 0.61), (0.48, 0.7, 0.54)], ("Body",), (1, 1, 1, 1, 1), []),
    "MAGAZINE": ("L", wrist((0.07, 0.12, -1.0), (-1, 0, 0), (-0.032, -0.160, 0.008)), [(0.22, 0.93, 0.72), (0.35, 1.0, 0.60), (0.40, 1.0, 0.60), (0.45, 1.0, 0.57), (0.44, 0.69, 0.40)], ("Magazine",), (1, 1, 1, 1, 1), []),
    "HANDLE": ("L", wrist((0.43, 0.67, -0.62), (-1, 0, 0), (-0.055, -0.039, -0.055)), [(0.45, 1.0, 0.80), (0.60, 1.1, 0.80), (0.75, 1.1, 0.80), (0.85, 1.1, 0.80), (0.39, 0.6, 0.50)], ("Body", "Handle"), (0, 0, 0, 0, 0), [(0, 2, (-0.040, 0.0140, -0.0970)), (1, 2, (-0.040, 0.0080, -0.0970))]),
}
SIDE, W0, SEED, PARTS, WEIGHT, TARGETS = POSES[NAME]
near = C @ W0.translation
pieces = []
for p in PARTS:
    for vs, fs in DATA["gun"][p]:
        vs = [Vector(v) for v in vs]
        lo = Vector(min(v[i] for v in vs) for i in range(3))
        hi = Vector(max(v[i] for v in vs) for i in range(3))
        d = Vector(max(lo[i] - near[i], 0, near[i] - hi[i]) for i in range(3)).length
        if d < 0.17:
            pieces.append((BVHTree.FromPolygons(vs, fs), vs, fs, lo, hi))
av, af = [], []
for _, vs, fs, _, _ in pieces:
    n = len(av)
    av += vs
    af += [[n + i for i in f] for f in fs]
GUN = BVHTree.FromPolygons(av, af)
RAY = Vector((0.237, 0.531, 0.813)).normalized()
HAND = {k: ([Vector(q) for q in v[0]], v[1]) for k, v in DATA["heavy"].items() if k[0] == SIDE and not k.endswith("Palm")}
PALM = []
pv, pf = [], []
for vs, fs in DATA["heavy"][SIDE + "Palm"]:
    n = len(pv)
    pv += [Vector(v) for v in vs]
    pf += [[n + i for i in f] for f in fs]


def inside(q):
    for t, _, _, lo, hi in pieces:
        if any(q[i] < lo[i] or q[i] > hi[i] for i in range(3)):
            continue
        n, at = 0, q.copy()
        while n < 30:
            hit = t.ray_cast(at, RAY)
            if hit[0] is None:
                break
            n += 1
            at = hit[0] + RAY * 1e-6
        if n % 2:
            return True
    return False


def signed(q):
    r = GUN.find_nearest(q)[3]
    return -r if r < 0.02 and inside(q) else r


def cuts(vs, fs, m):
    return len(BVHTree.FromPolygons([m @ v for v in vs], fs).overlap(GUN))


def curl(i, k, c):
    s = 1.0 if SIDE == "R" else -1.0
    if k == 0:
        x, y, z = KNUCKLES[i]
        m = Matrix.Translation((x * s, y, z)) @ Matrix.Rotation(SPLAY[SIDE][i], 4, "Z") @ Matrix.Rotation(-c[0], 4, "X")
    else:
        m = Matrix.Translation((0, LENGTHS[i][k - 1], 0)) @ Matrix.Rotation(-c[k], 4, "X")
    return C @ m @ CI


PADS = {}
for i in range(5):
    for k in range(3):
        length = (*LENGTHS[i], DATA["tips"][i])[k]
        h = DATA["size"][(i, k)][1] * 0.82
        PADS[i, k] = [C @ Vector((0, y * length, -h)) for y in ((0.35, 0.65) if k < 2 else (0.50, 0.75))]
PALM_PADS = [C @ Vector((x * (1 if SIDE == "R" else -1), y, d)) for x, y, d in ((-0.022, 0.030, -0.0200), (0.020, 0.034, -0.0180))]


def finger(i, c, base, want):
    m, cost, hit = base, 0.0, 0
    for k in range(3):
        m = m @ curl(i, k, c)
        vs, fs = HAND[f"{SIDE}{FINGERS[i]}{k + 1}"]
        n = cuts(vs, fs, m)
        hit += n
        cost += 0.012 * (n > 0) + 0.0006 * min(n, 25)
        if WEIGHT[i]:
            for q in PADS[i, k]:
                r = signed(m @ q)
                cost += (0.35, 0.6, 1.0)[k] * (min(r, 0.04) if r > 0 else -4 * r)
        for a, b, at in want:
            if (a, b) == (i, k):
                cost += (2.5 if i < 4 else 0.8) * ((m @ PADS[i, k][1]) - C @ Vector(at)).length
    cost += 0.0040 * sum((a - b) ** 2 for a, b in zip(c, SEED[i])) + 0.02 * sum(max(0.0, -a) for a in c[1:])
    return cost, hit


def wide(i, base, n=250):
    c = [tuple(random.uniform(a, b) for a, b in ((-0.6, 1.3), (0, 1.5), (0, 1.3))) for _ in range(n)]
    return min(((finger(i, q, base, TARGETS), q) for q in c), key=lambda e: e[0][0])


def place(d):
    turn = Euler(d[3:6]).to_matrix().to_4x4()
    return Matrix.Translation(d[:3]) @ W0 @ turn


def palm_cost(d):
    w = place(d)
    base = C @ w @ CI
    n = cuts(pv, pf, base)
    cost = 0.05 * (n > 0) + 0.001 * min(n, 40)
    if WEIGHT[1]:
        cost += sum(abs(signed(base @ q)) for q in PALM_PADS) * 1.5
    cost += 0.10 * Vector(d[:3]).length + 0.012 * Vector(d[3:6]).length
    return cost, n, base


def solve_fingers(base, start, rounds):
    out = []
    for i in range(5):
        cur = (finger(i, start[i], base, TARGETS), start[i])
        step = 0.20
        for _ in range(rounds):
            c = tuple(min(max(x + random.gauss(0, step), lo), hi) for x, lo, hi in zip(cur[1], (-0.6, 0, 0), (1.4, 1.65, 1.4)))
            e = finger(i, c, base, TARGETS)
            if e[0] < cur[0][0]:
                cur = (e, c)
            else:
                step = max(step * 0.95, 0.01)
        out.append(cur)
    return out


end = time.time() + LIMIT
d = [0.0] * 6
pc, pn, base = palm_cost(d)
best = (pc, d, pn, [min(a, wide(i, base, 160), key=lambda q: q[0][0]) for i, a in enumerate(solve_fingers(base, SEED, 60))])
total = lambda b: b[0] + sum(f[0][0] for f in b[3])
step, tries = 1.0, 0
while time.time() < end - LIMIT * 0.2:
    tries += 1
    e = [x + random.gauss(0, s * step) for x, s in zip(best[1], (0.006, 0.006, 0.006, 0.10, 0.10, 0.10))]
    e = [min(max(x, -lim), lim) for x, lim in zip(e, (0.022, 0.022, 0.022, 0.40, 0.40, 0.40))]
    pc, pn, base = palm_cost(e)
    if pc > total(best):
        continue
    f = solve_fingers(base, [q[1] for q in best[3]], 9)
    if tries % 12 == 0:
        i = random.randrange(5)
        f[i] = min(f[i], wide(i, base, 60), key=lambda q: q[0][0])
    new = (pc, e, pn, f)
    if total(new) < total(best):
        best = new
        step = min(step * 1.2, 1.2)
    else:
        step = max(step * 0.985, 0.05)
_, _, base = palm_cost(best[1])
if SIDE == "R":
    tries_s = []
    for a in (0.5, 0.7, 0.9, 1.09, 1.25):
        SPLAY["R"][4] = a
        tries_s.append((wide(4, base), a))
    (e, c), a = min(tries_s, key=lambda q: q[0][0][0])
    SPLAY["R"][4] = a
    best = (*best[:3], best[3][:4] + [(e, c)])
    print('thumb splay', a)
else:
    best = (*best[:3], [min(q, wide(i, base), key=lambda q: q[0][0]) for i, q in enumerate(best[3])])
while time.time() < end:
    f = solve_fingers(base, [q[1] for q in best[3]], 20)
    best = (*best[:3], [min(a, b, key=lambda q: q[0][0]) for a, b in zip(best[3], f)])
w = place(best[1])
print(NAME, "tries", tries, "cost %.4f" % total(best), "palm cuts", best[2], "palm pad gaps mm", ["%.1f" % (signed(base @ q) * 1000) for q in PALM_PADS])
for i, ((cost, hit), c) in enumerate(best[3]):
    m, g = base, []
    for k in range(3):
        m = m @ curl(i, k, c)
        g.append(min((signed(m @ q) for q in PADS[i, k]), key=abs) * 1000)
    print("  %-7s curls %5.2f %5.2f %5.2f cuts %d pad gaps mm %5.1f %5.1f %5.1f" % (FINGERS[i], *c, hit, *g))
json.dump({"wrist": [list(r) for r in w], "curls": [list(f[1]) for f in best[3]], "cost": total(best), "splay": SPLAY[SIDE][4]}, open(f"{HERE}/grips/{NAME}{args[2] if len(args) > 2 else ''}.json", "w"))
