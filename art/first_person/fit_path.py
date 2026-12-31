"""Finds the arcs the left hand takes between two holds without touching the rifle, and reports the gap of every finger.

blender -b -P fit_path.py -- gaps | thumb | AIM | REACH | RACK | SETTLE [seconds]
The same formula as rifle_view.gd: wrist = a.interpolate_with(b, w), turned by twist and moved by offset times sin(w * PI);
the fingers open to OPEN in between.
"""
import json, math, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE]
import numpy as np
import field

args = sys.argv[sys.argv.index("--") + 1:]
WHAT, LIMIT = args[0], float(args[1]) if len(args) > 1 else 40.0
rng = np.random.default_rng(3)
gun = field.fields()
FINGERS = ["Index", "Middle", "Ring", "Little", "Thumb"]
LENGTHS = [(0.032, 0.024), (0.039, 0.026), (0.035, 0.024), (0.029, 0.019), (0.027, 0.024)]
KNUCKLES = [(-0.0341, 0.068, 0.0), (-0.0121, 0.069, 0.0), (0.0121, 0.068, 0.0), (0.0341, 0.060, 0.0), (-0.0352, 0.024, -0.002)]
SPLAY = {"R": [0.28, 0.036, -0.045, -0.11, 0.90], "L": [-0.12, -0.036, 0.045, 0.11, -0.79]}
OPEN = np.array([(0.02, 0.19, 0.16), (0.06, 0.20, 0.17), (0.10, 0.24, 0.19), (0.18, 0.30, 0.28), (0.06, 0.33, 0.18)])
MAG_CENTER = np.array((0.0, -0.119, -0.058))
grips = {n: json.load(open(f"{HERE}/grips/{n}.json")) for n in ("TRIGGER", "HIP_GRIP", "HANDGUARD", "MAGAZINE", "HANDLE")}
meshes = {k: field.load(k + "_hand") for k in ("heavy", "climber")}


def cloud(piece, n):
    v = np.concatenate([np.unique(np.round(meshes[k][piece][0], 5), axis=0) for k in meshes])
    return v if len(v) <= n else v[rng.choice(len(v), n, replace=False)]


def turn(axis, a):
    c, s = math.cos(a), math.sin(a)
    m = np.eye(4)
    i, j = {"x": (1, 2), "y": (2, 0), "z": (0, 1)}[axis]
    m[i, i], m[i, j], m[j, i], m[j, j] = c, -s, s, c
    return m


def shift(v):
    m = np.eye(4)
    m[:3, 3] = v
    return m


euler = lambda e: turn("y", e[1]) @ turn("x", e[0]) @ turn("z", e[2])


def quat(m):
    w = math.sqrt(max(0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
    if w > 0.05:
        return np.array((w, (m[2, 1] - m[1, 2]) / 4 / w, (m[0, 2] - m[2, 0]) / 4 / w, (m[1, 0] - m[0, 1]) / 4 / w))
    i = int(np.argmax(np.diag(m)[:3])); j, k = (i + 1) % 3, (i + 2) % 3
    s = math.sqrt(1 + m[i, i] - m[j, j] - m[k, k]) * 2
    q = np.zeros(4); q[0] = (m[k, j] - m[j, k]) / s; q[1 + i] = s / 4; q[1 + j] = (m[j, i] + m[i, j]) / s; q[1 + k] = (m[k, i] + m[i, k]) / s
    return q


def between(a, b, w):
    p, q = quat(a), quat(b)
    if p @ q < 0:
        q = -q
    t = math.acos(min(1, p @ q))
    r = p if t < 1e-5 else (math.sin((1 - w) * t) * p + math.sin(w * t) * q) / math.sin(t)
    W, x, y, z = r / np.linalg.norm(r)
    m = np.eye(4)
    m[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * W), 2 * (x * z + y * W)], [2 * (x * y + z * W), 1 - 2 * (x * x + z * z), 2 * (y * z - x * W)], [2 * (x * z - y * W), 2 * (y * z + x * W), 1 - 2 * (x * x + y * y)]]
    m[:3, 3] = a[:3, 3] * (1 - w) + b[:3, 3] * w
    return m


def joints(side, wrist, curls):
    s = 1 if side == "R" else -1
    out = {side + "Palm": wrist}
    for i, f in enumerate(FINGERS):
        x, y, z = KNUCKLES[i]
        m = wrist @ shift((x * s, y, z)) @ turn("z", SPLAY[side][i]) @ turn("x", -curls[i][0])
        out[f"{side}{f}1"] = m
        for k in (1, 2):
            m = m @ shift((0, LENGTHS[i][k - 1], 0)) @ turn("x", -curls[i][k])
            out[f"{side}{f}{k + 1}"] = m
    return out


smooth = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(min(1, max(0, (x - a) / (b - a))))
# How far the fingers open, and when they begin to close.
SHARE = float(args[2]) if len(args) > 2 and WHAT != "thumb" else 1.0
CLOSE = float(args[3]) if len(args) > 3 else 0.70
opened = lambda w: SHARE * smooth(0.0, 0.30, w) * (1 - smooth(CLOSE, 1.0, w))


def path(a, b, w, p):
    """a and b are (wrist, curls)."""
    s = math.sin(w * math.pi)
    m = between(a[0], b[0], w)
    at = m[:3, 3] + np.array(p[:3]) * s
    m = m @ euler(np.array(p[3:6]) * s)
    m[:3, 3] = at
    c = np.array(a[1]) * (1 - w) + np.array(b[1]) * w
    o = opened(w)
    return m, c * (1 - o) + OPEN * o


grip = lambda n: (np.array(grips[n]["wrist"]), np.array(grips[n]["curls"]))
tilt = euler((-0.35, 0.13, -0.53))
fresh = shift(np.array((-0.21, -0.39, 0.055)) + MAG_CENTER - tilt[:3, :3] @ MAG_CENTER) @ tilt
fetch = (fresh @ grip("MAGAZINE")[0], grip("MAGAZINE")[1])
t_of = lambda w: 0.025 + 0.195 * np.interp(w, [smooth(0, 1, x) for x in np.linspace(0, 1, 60)], np.linspace(0, 1, 60))
PATHS = {"AIM": (grip("HIP_GRIP"), grip("HANDGUARD"), lambda w: 1, (-0.05, -0.04, 0, 0, 0, 0)),
         "REACH": (grip("HIP_GRIP"), fetch, lambda w: t_of(w) < 0.115, (-0.05, 0, -0.02, 0, 0, 0)),
         "RACK": (grip("MAGAZINE"), grip("HANDLE"), lambda w: 1, (-0.087, 0, 0, 0, 0, 0)),
         "SETTLE": (grip("HANDLE"), grip("HIP_GRIP"), lambda w: 1, (-0.105, -0.071, -0.012, 0, 0, 0))}

if WHAT in ("gaps", "thumb"):
    full = {k: cloud(k, 100000) for k in meshes["heavy"] if not k.endswith("Forearm")}
    near = lambda q: np.minimum(np.minimum(gun["Body"](q), gun["Magazine"](q)), gun["Handle"](q))
    def gap(side, w, c, only=None):
        return {k: near((full[k] @ m.T)[:, :3]).min() * 1000 for k, m in joints(side, w, c).items() if only is None or only in k}
    if WHAT == "thumb":
        for name in ("HIP_GRIP", "HANDGUARD"):
            w, c = grip(name)
            seed, best = c[4].copy(), None
            for i in range(6000):
                t = seed + rng.normal(0, 0.5, 3) if i < 3000 else best[1] + rng.normal(0, 0.05, 3)
                if (t < (-0.6, 0, 0)).any() or (t > (1.3, 1.4, 1.3)).any():
                    continue
                c[4] = t
                g = gap("L", w, c, "Thumb")
                cost = sum(max(0, 0.1 - v) * 10 for v in g.values()) + abs(g["LThumb3"] - 0.2) + 0.3 * abs(g["LThumb2"] - 0.5) + 0.15 * np.linalg.norm(t - seed)
                if best is None or cost < best[0]:
                    best = (cost, t, g)
            print(name, "thumb", np.round(best[1], 3).tolist(), {k: round(float(v), 1) for k, v in best[2].items()}, "was", np.round(seed, 2).tolist())
            if len(args) > 2:
                grips[name]["curls"][4] = [round(float(x), 4) for x in best[1]]
                json.dump(grips[name], open(f"{HERE}/grips/{name}.json", "w"))
    for name, d in grips.items():
        side = "R" if name == "TRIGGER" else "L"
        g = gap(side, *grip(name))
        print("%-10s least distance to the rifle, mm:" % name, " ".join("%s %.1f" % (k[1:], v) for k, v in g.items()))
else:
    a, b, loaded, start = PATHS[WHAT]
    clouds = {k: cloud(k, 170) for k in meshes["heavy"] if k[0] == "L" and not k.endswith("Forearm")}
    ws = [0.02, 0.05, 0.09, 0.13, 0.18, 0.24, 0.31, 0.4, 0.5, 0.6, 0.69, 0.76, 0.82, 0.87, 0.91, 0.94, 0.96, 0.975, 0.99]

    def cost(p, tell=False, use=ws):
        q, mag = [], []
        for w in use:
            m, c = path(a, b, w, p)
            j = joints("L", m, c)
            pts = np.concatenate([(clouds[k] @ j[k].T)[:, :3] for k in clouds])
            q.append(pts); mag.append(bool(loaded(w)))
        q = np.array(q)
        d = np.minimum(gun["Body"](q), gun["Handle"](q))
        for i, m in enumerate(mag):
            if m:
                d[i] = np.minimum(d[i], gun["Magazine"](q[i]))
        deep = np.maximum(0, -d.min(1) * 1000 - 0.3)
        if tell:
            return deep + 0.3 * (deep > 0)
        return deep.sum() + 0.3 * np.maximum(0, -d * 1000 - 0.3).mean(1).sum() + 6 * np.linalg.norm(p[:3]) + 0.35 * np.linalg.norm(p[3:])

    end = time.time() + LIMIT
    best = min(((cost(p), p) for p in [np.array(start, float)] + [np.array(start) + np.r_[rng.normal(0, 0.05, 3), rng.normal(0, 0.4, 3)] for _ in range(150)]), key=lambda e: e[0])
    size = 1.0
    while time.time() < end:
        p = best[1] + np.r_[rng.normal(0, 0.02, 3), rng.normal(0, 0.15, 3)] * size
        if np.abs(p[:3]).max() > 0.16 or np.abs(p[3:]).max() > 1.0:
            continue
        c = cost(p)
        if c < best[0]:
            best, size = (c, p), min(1.3, size * 1.15)
        else:
            size = max(0.04, size * 0.985)
    clouds = {k: cloud(k, 100000) for k in clouds}
    fine = np.linspace(0.01, 0.99, 50)
    deep = cost(best[1], True, fine)
    print(WHAT, SHARE, CLOSE, "cost %.2f offset %s twist %s; deepest %.1f mm at w %.2f, %d of 50 steps over 1 mm" % (best[0], np.round(best[1][:3], 3).tolist(), np.round(best[1][3:], 2).tolist(), deep.max(), fine[deep.argmax()], (deep > 1).sum()))
