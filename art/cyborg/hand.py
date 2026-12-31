"""Forearm, wrist and hand shared by both bodies and by the first-person view.

Frame as in game/combat/hands/rigid_hand.gd: +Y toward the fingertips, +Z out of the back of the
hand, thumb at -X on the right hand, wrist at the origin. Knuckles and lengths are the game's.
"""
import json
import math
import os

import bpy
from mathutils import Matrix, Vector

from kit import P, Part, blade, groove, hull, loft, mirrored, plate, slot, tube

FOREARM = 0.266
FINGERS = ["Index", "Middle", "Ring", "Little", "Thumb"]
LENGTHS = [(0.032, 0.024), (0.039, 0.026), (0.035, 0.024), (0.029, 0.019), (0.027, 0.024)]
TIPS = [0.022, 0.024, 0.022, 0.019, 0.023]
KNUCKLES = [(-0.0341, 0.068, 0.0), (-0.0121, 0.069, 0.0), (0.0121, 0.068, 0.0), (0.0341, 0.060, 0.0), (-0.0352, 0.024, -0.002)]
SPLAY = {"RR": [0.10, 0.03, -0.035, -0.09, 0.42], "LR": [-0.10, -0.03, 0.035, 0.09, -0.42], "R": [0.28, 0.036, -0.045, -0.11, 1.09], "L": [-0.12, -0.036, 0.045, 0.11, -0.79]}
REST = [(0.22, 0.34, 0.26), (0.28, 0.42, 0.30), (0.34, 0.46, 0.32), (0.40, 0.50, 0.34), (0.42, 0.34, 0.26)]
# Both hands as they close on the rifle: the first-person grips.
_GRIPS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "first_person", "grips")
_right, _left = (json.load(open(os.path.join(_GRIPS, n + ".json"))) for n in ("TRIGGER", "HIP_GRIP"))
TRIGGER = [tuple(c) for c in _right["curls"]]
GUARD = [tuple(c) for c in _left["curls"]]
# The fist round the reverse-held knife: KNIFE_CURL in game/combat/weapons/weapon_view.gd.
KNIFE = [(0.519, 1.378, 0.972), (0.565, 1.619, 0.903), (0.711, 1.316, 0.887), (0.855, 1.106, 0.808), (0.450, 0.250, 0.250)]
SPLAY["R"][4] = _right["splay"]


def H(x, y, d):
    return (x, y, -d)


def G(rows):
    return [[H(*q) for q in r] for r in rows]


def segment(p, i, k, fine=True):
    """One finger bone: dark pad below, armour cap above, drum at the joint."""
    length = (*LENGTHS[i], TIPS[i])[k]
    w = (0.0100, 0.0092, 0.0084)[k] * (1.08 if i == 4 else 0.93 if i == 3 else 1.0)
    h = (0.0105, 0.0096, 0.0086)[k]
    tip = k == 2
    e = length - (0.0 if tip else 0.0035)
    tube(p, H(-w * 0.86, 0, -0.001), H(w * 0.86, 0, -0.001), 0.0068 - 0.0006 * k, n=8 if fine else 6, kind="mech", w=0)
    n = 0.62 if tip else 0.94
    hull(p, [H(s * w * a, y, d) for s in (-1, 1) for a, y, d in
             ((0.72, 0.003, -h * 0.80), (0.86, 0.003, 0.0), (0.72 * n, e * 0.96, -h * (0.55 if tip else 0.80)), (0.86 * n, e * 0.97, 0.0))],
         "mech", 0, bright=False)
    a = 0.0045 if k else 0.007
    hull(p, [H(s * w * q, y, d) for s in (-1, 1) for q, y, d in
             ((1.0, a, -0.001), (0.95, a, h * 0.55), (0.50, a + 0.0015, h), (0.42, a - 0.002, h * 0.9),
              (0.98 * n, e, -0.001), (0.90 * n, e, h * (0.25 if tip else 0.50)), (0.42 * n, e + 0.001, h * (0.42 if tip else 0.92)))],
         "armor", 0.0010 if fine or k == 0 else 0, 24, bright="crease")


def palm(p, heavy=True, fine=True):
    b = 1.0 if fine else 0.0
    # Wrist: a drum across, a collar, and the dark inner hand.
    tube(p, H(-0.020, 0, 0), H(0.020, 0, 0), 0.0165, n=12, kind="steel", w=0.0015 * b)
    hull(p, [H(s * x, y, d) for s in (-1, 1) for x, y, d in
             ((0.022, 0.008, -0.013), (0.023, 0.008, 0.009), (0.037, 0.030, -0.017), (0.039, 0.034, 0.008), (0.040, 0.058, 0.006),
              (0.037, 0.060, -0.013))], "mech", 0.0015 * b, 20, bright=False)
    # Heel and palm pads.
    hull(p, [H(x, y, d) for x, y, d in ((-0.040, 0.018, -0.008), (-0.040, 0.040, -0.010), (-0.010, 0.050, -0.016), (-0.008, 0.012, -0.016),
                                       (-0.036, 0.020, -0.021), (-0.034, 0.038, -0.022), (-0.012, 0.044, -0.023), (-0.012, 0.016, -0.023))],
         "plate2", 0.0015 * b, 20, bright=False)
    hull(p, [H(x, y, d) for x, y, d in ((0.004, 0.014, -0.014), (0.034, 0.020, -0.012), (0.039, 0.050, -0.010), (0.006, 0.052, -0.014),
                                       (0.008, 0.018, -0.021), (0.030, 0.024, -0.020), (0.032, 0.046, -0.019), (0.008, 0.048, -0.021))],
         "plate2", 0.0015 * b, 20, bright=False)
    # Back of the hand: one creased plate, its front edge a shallow chevron.
    back = plate(p, G([
        [(-0.025, 0.010, 0.012), (-0.010, 0.005, 0.0185), (0.006, 0.004, 0.0185), (0.026, 0.010, 0.012)],
        [(-0.043, 0.030, 0.006), (-0.018, 0.024, 0.0215), (0.009, 0.023, 0.0215), (0.043, 0.027, 0.006)],
        [(-0.045, 0.050, 0.005), (-0.020, 0.053, 0.0195), (0.008, 0.053, 0.0195), (0.045, 0.043, 0.005)]]),
        0.008, "armor", 0.0014, inside=H(0, 0.03, -0.03))
    slot(back, [H(-0.0075, 0.013, 0.02), H(-0.0095, 0.026, 0.02), H(-0.0075, 0.046, 0.02), H(-0.0035, 0.046, 0.02),
                H(-0.0052, 0.026, 0.02), H(-0.0035, 0.013, 0.02)], (0, 0, -1), 0.003, 0.0011)
    if fine:
        groove(back, [H(0.014, 0.012, 0.02), H(0.019, 0.028, 0.02), H(0.014, 0.050, 0.02)], (0, 0, -1), 0.0012, 0.0012, step=0.006)
    # Knuckle guard: one faceted cap per finger, stepped like scales.
    for i, (x, y, _) in enumerate(KNUCKLES[:4]):
        w = 0.0108 if i < 3 else 0.0100
        hull(p, [H(x + s * w * a, y + b, d) for s in (-1, 1) for a, b, d in
                 ((0.92, -0.013, 0.006), (0.80, -0.013, 0.0155), (0.55, -0.007, 0.0185), (0.45, 0.004, 0.0165), (0.90, 0.004, 0.005),
                  (0.80, 0.006, 0.010))], "armor", 0.0011 * b, 22, bright="crease")
    # Thumb root.
    hull(p, [H(*q) for q in ((-0.026, 0.010, 0.004), (-0.026, 0.010, -0.013), (-0.045, 0.024, -0.010), (-0.046, 0.026, 0.004),
                            (-0.038, 0.040, 0.006), (-0.036, 0.040, -0.011), (-0.034, 0.018, 0.010), (-0.036, 0.034, 0.010))], "armor", 0.0014 * b, 22)


def forearm(p, heavy=True):
    """y runs from -0.266 at the elbow to 0 at the wrist."""
    s = 1.0 if heavy else 0.86
    q = lambda rows: G([[(x * s, y, d * s) for x, y, d in r] for r in rows])
    r = lambda y, w, a, b: [H(x * w * s, y, d * (a if d > 0 else b) * s) for x, d in
                            ((0.5, 0.92), (0.95, 0.4), (0.95, -0.4), (0.5, -0.92), (-0.5, -0.92), (-0.95, -0.4), (-0.95, 0.4), (-0.5, 0.92))]
    # Elbow drum across the bend axis, dark core, ribbed wrist.
    loft(p, [r(-0.250, 0.030, 0.034, 0.030), r(-0.215, 0.038, 0.036, 0.034), r(-0.130, 0.036, 0.034, 0.032), r(-0.035, 0.024, 0.022, 0.021)], "mech", 0)
    for y, w in ((-0.034, 0.0265), (-0.025, 0.0250), (-0.016, 0.0230)):
        loft(p, [r(y - 0.004, w * 0.90, w * 0.86, w * 0.86), r(y, w, w * 0.96, w * 0.96), r(y + 0.004, w * 0.90, w * 0.86, w * 0.86)], "mech", 0)
    # Dorsal blade plate: a long keel from behind the elbow to the wrist.
    top = plate(p, q([
        [(-0.046, -0.232, 0.010), (-0.030, -0.250, 0.040), (0.006, -0.262, 0.056), (0.038, -0.292, 0.044), (0.056, -0.318, 0.016)],
        [(-0.053, -0.190, 0.010), (-0.032, -0.190, 0.046), (0.006, -0.190, 0.060), (0.040, -0.195, 0.044), (0.057, -0.200, 0.010)],
        [(-0.050, -0.120, 0.008), (-0.028, -0.118, 0.041), (0.006, -0.116, 0.052), (0.034, -0.118, 0.040), (0.050, -0.122, 0.008)],
        [(-0.038, -0.046, 0.006), (-0.020, -0.034, 0.030), (0.004, -0.024, 0.036), (0.024, -0.036, 0.029), (0.037, -0.050, 0.006)]]),
        0.009, "armor", 0.0022, inside=H(0, -0.13, 0))
    slot(top, [H(-0.034 * s, -0.176, 0.045 * s), H(-0.030 * s, -0.120, 0.04 * s), H(-0.022 * s, -0.098, 0.04 * s), H(-0.018 * s, -0.098, 0.04 * s),
               H(-0.0235 * s, -0.121, 0.04 * s), H(-0.0245 * s, -0.176, 0.045 * s)], (-0.55, 0, -0.85), 0.0045, 0.0016)
    groove(top, [H(0.020 * s, -0.255, 0.05), H(0.022 * s, -0.168, 0.05), H(0.031 * s, -0.150, 0.05), H(0.027 * s, -0.062, 0.05)], (0.3, 0, -0.95), 0.0017, 0.0018)
    # Second, shorter layer riding on the keel near the wrist.
    plate(p, q([
        [(-0.013, -0.106, 0.050), (0.005, -0.120, 0.0585), (0.022, -0.106, 0.049)],
        [(-0.016, -0.070, 0.044), (0.005, -0.066, 0.0510), (0.022, -0.070, 0.043)],
        [(-0.010, -0.020, 0.036), (0.004, -0.008, 0.0390), (0.016, -0.020, 0.035)]]), 0.007, "accent", 0.0016, inside=H(0, -0.06, 0))
    # Under shell.
    low = plate(p, q([
        [(0.050, -0.236, 0.000), (0.036, -0.226, -0.036), (0.0, -0.216, -0.046), (-0.034, -0.212, -0.036), (-0.047, -0.216, 0.000)],
        [(0.050, -0.180, -0.001), (0.032, -0.180, -0.038), (0.0, -0.180, -0.047), (-0.030, -0.180, -0.038), (-0.049, -0.180, -0.001)],
        [(0.045, -0.115, -0.001), (0.026, -0.115, -0.033), (0.0, -0.115, -0.040), (-0.026, -0.115, -0.033), (-0.045, -0.115, -0.001)],
        [(0.034, -0.050, -0.001), (0.020, -0.044, -0.024), (0.0, -0.040, -0.028), (-0.020, -0.044, -0.024), (-0.034, -0.050, -0.001)]]),
        0.008, "plate2", 0.0020, inside=H(0, -0.13, 0))
    # Glow sunk in the seam between the shells, on both sides.
    for k in (-1, 1):
        hull(p, [H(k * x * s, y, d) for x, y, d in ((0.0465, -0.205, 0.0045), (0.0475, -0.180, -0.0005), (0.0475, -0.180, 0.0095), (0.0435, -0.115, 0.0000),
                                                  (0.0435, -0.115, 0.0080), (0.0345, -0.060, 0.0035), (0.034, -0.180, 0.0045), (0.030, -0.080, 0.0035))], "glow", 0, bright=False)


def curl(i, k, c, side, rest=False):
    """Joint matrix (Blender space) of bone k of finger i relative to its parent."""
    sgn = 1.0 if side == "R" else -1.0
    if k == 0:
        x, y, z = KNUCKLES[i]
        at = Vector((x * sgn, y, z))
        r = Matrix.Rotation(SPLAY[side + "R" if rest else side][i], 4, "Z") @ Matrix.Rotation(-c[0], 4, "X")
    else:
        at = Vector((0, LENGTHS[i][k - 1], 0))
        r = Matrix.Rotation(-c[k], 4, "X")
    C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    return C @ Matrix.Translation(at) @ r @ C.inverted()


def make_sources(heavy=True, fine=True):
    """Separate source objects, named like the game's hands: RPalm, RForearm, RIndex1 ..."""
    out = {}
    jobs = [("Palm", lambda p: palm(p, heavy, fine)), ("Forearm", lambda p: forearm(p, heavy))]
    jobs += [(f"{FINGERS[i]}{k + 1}", lambda p, i=i, k=k: segment(p, i, k, fine)) for i in range(5) for k in range(3)]
    for name, make in jobs:
        p = Part("R" + name, None, (0, 0, 0))
        make(p)
        out["R" + name] = p.objects
        out["L" + name] = [mirrored(o) for o in p.objects]
    return out


def hand_objects(src, side, pose):
    """Copies of palm and fingers in one fixed pose, in the hand frame."""
    out = []

    def add(name, m):
        for o in src[side + name]:
            me = o.data.copy()
            me.transform(m)
            c = bpy.data.objects.new(o.name, me)
            c["hollow"] = o.get("hollow", False)
            bpy.context.scene.collection.objects.link(c)
            out.append(c)

    add("Palm", Matrix.Identity(4))
    for i, f in enumerate(FINGERS):
        m = Matrix.Identity(4)
        for k in range(3):
            m = m @ curl(i, k, pose[i], side, pose is REST)
            add(f"{f}{k + 1}", m)
    return out


def to_limb(side, drop=0.0):
    """Hand frame to a limb frame that hangs along -Y with the back of the hand facing outward."""
    k = 1.0 if side == "R" else -1.0
    # hand (x, y, z) -> godot limb: x -> k*z, y -> -y, z -> k*x
    g = Matrix(((0, 0, k, 0), (0, -1, 0, -drop), (k, 0, 0, 0), (0, 0, 0, 1)))
    C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    return C @ g @ C.inverted()
