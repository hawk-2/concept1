"""The plated set: the same bodies, deeper, with layered steel facets on top.

apply() runs after body.build(), before the left side is mirrored. Coordinates as in body.py
(x right, y up, f forward); plates are written for the heavy body after its deepening.
"""
import bmesh
import bpy
from mathutils import Vector

import kit
from kit import P, both, hull

# part: (width, depth in front of the axis, depth behind it) for what body.py already made.
GROW = {
    "Pelvis": (1.0, 1.10, 1.10), "Abdomen": (1.0, 1.12, 1.12), "Chest": (1.0, 1.10, 1.12),
    "PauldronR": (1.0, 1.08, 1.08), "UpperArmR": (1.16, 1.19, 1.19),
    "TassetR": (1.02, 1.08, 1.08), "ThighR": (1.06, 1.11, 1.11), "ShinR": (1.06, 1.15, 1.15),
}
# The climber's rails lie close round its back, so its chest only grows forward.
CLIMBER_CHEST = (1.0, 1.11, 1.0)


def facet(p, pts, n, t=0.012, kind="armor", inset=0.011, keel=0.0, w=0.0032):
    """A flat steel plate: sloped chamfer up from the outline, a flat or ridged face, open back."""
    n = P(n).normalized()
    base = [P(q) for q in pts]
    mid = sum(base, Vector()) / len(base)
    bm = bmesh.new()
    low = [bm.verts.new(q - n * 0.004) for q in base]
    top = [bm.verts.new(q + (mid - q).normalized() * inset + n * t) for q in base]
    m = len(base)
    faces = [bm.faces.new((low[i], low[(i + 1) % m], top[(i + 1) % m], top[i])) for i in range(m)]
    if keel:
        c = bm.verts.new(mid + n * (t + keel))
        faces += [bm.faces.new((top[i], top[(i + 1) % m], c)) for i in range(m)]
    else:
        faces.append(bm.faces.new(top))
    for f in faces:
        f.material_index = kit.SLOTS.index(kind)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.normal_update()
    if sum((f.normal.dot(n) * f.calc_area() for f in bm.faces)) < 0:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
        bm.normal_update()
    kit._bevel(bm, w, 17)
    ob = kit._object(bm)
    ob["hollow"] = True
    p.objects.append(ob)


def seam(p, a, b, n, width=0.006):
    """A lit strip lying in the gap under a plate's edge."""
    a, b, n = Vector(a), Vector(b), Vector(n).normalized()
    s = (b - a).cross(n).normalized() * (width / 2)
    pts = [a + s, b + s, b - s, a - s]
    pts += [q - n * 0.006 for q in pts]
    hull(p, [tuple(q) for q in pts], "glow", 0, bright=False)


def chest(p, k, H):
    def side(p):
        S = lambda pts: [(x * k, y, f) for x, y, f in pts]
        # Upper breast layer, riding over the breast plate and its light.
        facet(p, S([(0.024, 1.492, 0.132), (0.086, 1.508, 0.124), (0.142, 1.482, 0.100), (0.158, 1.430, 0.118), (0.098, 1.408, 0.180), (0.024, 1.392, 0.194)]),
              (0.2, 0.25, 1), 0.019, keel=0.010)
        seam(p, *S([(0.030, 1.388, 0.184), (0.100, 1.402, 0.168)]), (0.1, -0.2, 1))
        # Rib layer.
        facet(p, S([(0.030, 1.296, 0.146), (0.084, 1.322, 0.136), (0.134, 1.348, 0.098), (0.112, 1.296, 0.098), (0.046, 1.254, 0.130)]),
              (0.35, -0.15, 1), 0.017, "armor", keel=0.007)
        # Cap over the shoulder yoke.
        facet(p, S([(0.104, 1.556, 0.058), (0.150, 1.536, 0.046), (0.176, 1.526, -0.010), (0.160, 1.532, -0.062), (0.104, 1.566, -0.056)]),
              (0.3, 1, 0), 0.014, "plate2", keel=0.004)
        if H:
            # Back: a blade plate and a lower one, inside the jetpack's track.
            facet(p, [(0.022, 1.522, -0.132), (0.086, 1.518, -0.142), (0.142, 1.474, -0.122), (0.130, 1.404, -0.142), (0.076, 1.372, -0.152), (0.022, 1.398, -0.158)],
                  (0.25, 0, -1), 0.018, keel=0.006)
            facet(p, [(0.014, 1.352, -0.128), (0.074, 1.340, -0.130), (0.098, 1.300, -0.100), (0.042, 1.250, -0.094), (0.014, 1.256, -0.098)],
                  (0.2, -0.1, -1), 0.014, "plate2")
            seam(p, (0.020, 1.374, -0.144), (0.078, 1.362, -0.142), (0, 0, -1))
        else:
            # Only the spine grows on the climber: its rails run close outside this.
            facet(p, [(0.012, 1.520, -0.112), (0.046, 1.506, -0.114), (0.050, 1.390, -0.128), (0.012, 1.360, -0.122)],
                  (0, 0, -1), 0.014, "plate2", inset=0.008)
    both(p, side)
    throat(p, H)


def throat(p, H):
    """Armour on the neck, under the raised head: two gorget scales in front, a long guard each side."""
    n = 1.0 if H else 0.84

    def side(p):
        S = lambda pts: [(x * n, y, f) for x, y, f in pts]
        for y, f, t in ((1.566, 0.072, 0.010), (1.610, 0.082, 0.008)):
            facet(p, S([(0.001, y + 0.028, f + 0.004), (0.036, y + 0.040, f - 0.014), (0.028, y + 0.004, f - 0.006), (0.001, y - 0.020, f + 0.012)]),
                  (0.35, 0, 1), t, "armor", inset=0.005, w=0.0022)
        facet(p, S([(0.050, 1.680, 0.040), (0.050, 1.676, -0.006), (0.056, 1.610, -0.014), (0.052, 1.552, 0.040), (0.050, 1.600, 0.056)]),
              (1, 0, 0.25), 0.010, "plate2", inset=0.007, w=0.0022)
    both(p, side)


def abdomen(p, k):
    # A side plate each, so the narrow waist gains depth and not width.
    def side(p):
        facet(p, [(0.084 * k, 1.228, 0.050), (0.094 * k, 1.236, -0.038), (0.082 * k, 1.170, -0.044), (0.076 * k, 1.122, 0.000), (0.078 * k, 1.168, 0.054)],
              (1, 0, 0), 0.008, "plate2", inset=0.008)
    both(p, side)


def pelvis(p, k):
    def side(p):
        S = lambda pts: [(x * k, y, f) for x, y, f in pts]
        facet(p, S([(0.036, 1.088, 0.100), (0.092, 1.100, 0.062), (0.090, 1.040, 0.088), (0.052, 0.992, 0.098), (0.036, 1.008, 0.116)]),
              (0.4, 0, 1), 0.012, keel=0.004)
        facet(p, S([(0.012, 1.056, -0.122), (0.082, 1.060, -0.112), (0.096, 0.996, -0.114), (0.058, 0.920, -0.122), (0.014, 0.940, -0.132)]),
              (0.15, 0, -1), 0.016, keel=0.005)
        seam(p, *S([(0.014, 1.066, -0.122), (0.082, 1.070, -0.110)]), (0, 0.2, -1))
    both(p, side)


def upper_arm(p, s):
    # Out with the thickened arm under them.
    Q = lambda pts: [(x * s * 1.12, y, f * s * 1.12) for x, y, f in pts]
    facet(p, Q([(-0.028, -0.062, 0.050), (0.026, -0.058, 0.055), (0.046, -0.100, 0.042), (0.026, -0.202, 0.049), (-0.022, -0.174, 0.051)]),
          (0.15, 0, 1), 0.012, keel=0.004)
    facet(p, Q([(-0.028, -0.070, -0.052), (0.022, -0.064, -0.054), (0.036, -0.170, -0.048), (0.004, -0.214, -0.040), (-0.028, -0.166, -0.050)]),
          (0, 0, -1), 0.011, "plate2", keel=0.003)
    facet(p, Q([(0.062, -0.078, 0.026), (0.062, -0.070, -0.028), (0.064, -0.168, -0.034), (0.056, -0.226, -0.006), (0.064, -0.168, 0.028)]),
          (1, 0, 0), 0.010, inset=0.009)


def thigh(p, s):
    Q = lambda pts: [(x * s, y, f * s) for x, y, f in pts]
    facet(p, Q([(-0.036, -0.088, 0.096), (0.024, -0.072, 0.108), (0.062, -0.118, 0.080), (0.040, -0.206, 0.104), (0.008, -0.240, 0.112), (-0.038, -0.190, 0.100)]),
          (0.1, 0, 1), 0.017, keel=0.009)
    facet(p, Q([(0.084, -0.072, 0.034), (0.084, -0.080, -0.040), (0.084, -0.180, -0.056), (0.068, -0.308, -0.022), (0.070, -0.266, 0.034), (0.086, -0.160, 0.050)]),
          (1, 0, 0), 0.012, keel=0.004)
    facet(p, Q([(-0.040, -0.122, -0.096), (0.030, -0.116, -0.098), (0.052, -0.196, -0.084), (0.022, -0.306, -0.070), (-0.022, -0.300, -0.070), (-0.048, -0.200, -0.086)]),
          (0, 0, -1), 0.014, "armor", keel=0.005)
    seam(p, *Q([(-0.030, -0.250, 0.092), (0.006, -0.264, 0.098)]), (0, 0, 1))


def shin(p, s):
    Q = lambda pts: [(x * s, y, f * s) for x, y, f in pts]
    facet(p, Q([(-0.034, -0.140, 0.074), (0.006, -0.116, 0.092), (0.046, -0.140, 0.072), (0.032, -0.288, 0.060), (0.005, -0.342, 0.064), (-0.022, -0.288, 0.060)]),
          (0, 0, 1), 0.018, keel=0.010)
    facet(p, Q([(-0.036, -0.082, -0.090), (0.032, -0.082, -0.090), (0.048, -0.156, -0.090), (0.018, -0.268, -0.072), (-0.016, -0.268, -0.072), (-0.046, -0.156, -0.090)]),
          (0, 0, -1), 0.017, "plate2", keel=0.006)
    facet(p, Q([(0.068, -0.062, 0.010), (0.066, -0.072, -0.040), (0.068, -0.172, -0.048), (0.048, -0.300, -0.012), (0.052, -0.252, 0.022), (0.070, -0.142, 0.030)]),
          (1, 0, 0), 0.010, inset=0.010)
    seam(p, *Q([(0.062, -0.082, 0.036), (0.060, -0.180, 0.044)]), (0.8, 0, 0.6), 0.005)


def layers(parts, H):
    """Second layers: over the knee, low on the thigh, and along the top of the shoulder."""
    s = 1.0 if H else 0.85
    Q = lambda pts: [(x * s, y, f * s) for x, y, f in pts]
    facet(parts["ThighR"], Q([(-0.032, -0.262, 0.088), (0.010, -0.240, 0.104), (0.048, -0.268, 0.080), (0.032, -0.342, 0.072), (0.002, -0.366, 0.074), (-0.026, -0.338, 0.074)]),
          (0, 0, 1), 0.012, "plate2", keel=0.008)
    facet(parts["ShinR"], Q([(-0.032, 0.028, 0.096), (0.006, 0.062, 0.100), (0.044, 0.028, 0.094), (0.032, -0.030, 0.102), (0.006, -0.052, 0.106), (-0.022, -0.030, 0.102)]),
          (0, 0, 1), 0.010, inset=0.009, keel=0.009)
    pts = ([(0.058, 0.126, 0.032), (0.112, 0.088, 0.022), (0.124, 0.090, -0.062), (0.100, 0.114, -0.132), (0.060, 0.150, -0.102)] if H
           else [(0.044, 0.094, 0.030), (0.084, 0.060, 0.030), (0.092, 0.046, -0.040), (0.070, 0.060, -0.078), (0.042, 0.090, -0.050)])
    facet(parts["PauldronR"], pts, (0.55, 1, 0), 0.015 if H else 0.011, "plate2", keel=0.008 if H else 0.005)


def apply(parts, H):
    for name, part in parts.items():
        grow = CLIMBER_CHEST if name == "Chest" and not H else GROW.get(name)
        if not grow:
            continue
        sx, front, back = grow
        for ob in part.objects:
            for v in ob.data.vertices:
                # Blender space: y is forward.
                v.co.x *= sx
                v.co.y *= front if v.co.y > 0 else back
    chest(parts["Chest"], 1.0 if H else 0.875, H)
    abdomen(parts["Abdomen"], 1.0 if H else 0.90)
    pelvis(parts["Pelvis"], 1.0 if H else 0.88)
    upper_arm(parts["UpperArmR"], 1.0 if H else 0.84)
    thigh(parts["ThighR"], 1.0 if H else 0.85)
    shin(parts["ShinR"], 1.0 if H else 0.85)
    layers(parts, H)
