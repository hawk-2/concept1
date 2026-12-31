"""Both heads: a raptor's wedge wrapped in overlapping armour over a dark core.

The plates hang on four long lines that run from the face to the back of the skull: brow top,
eye line, cheek edge and jaw edge. Neighbouring plates share them, and one raked cut crosses
every row, so the seams read as one design. Each row stands proud of the one below it. Author space (x right, y up, f forward), head local; only the right side is written.
"""
import bmesh
from mathutils import Vector

import kit
from kit import hull, loft, ring

CHAMFER = 0.0028
INSIDE = Vector((0.0, 0.11, 0.0))  # every leaf faces away from here


def leaf(p, pts, kind="armor", t=0.008, lit=()):
    """A chamfered plate, folded if its corners ask for it. lit: the edges (by first corner) that catch the light."""
    q = [Vector(a) for a in pts]
    mid = sum(q, Vector()) / len(q)
    n = Vector()  # Newell's normal, right for notched outlines too
    for a, b in zip(q, q[1:] + q[:1]):
        n += (a - mid).cross(b - mid)
    n.normalize()
    lit = set(lit)
    if n.dot(mid - INSIDE) < 0:
        n.negate()
    top = []
    m = len(q)
    turn = sum((a - mid).cross(b - mid).dot(n) for a, b in zip(q, q[1:] + q[:1]))
    for i, a in enumerate(q):
        u = n.cross(a - q[i - 1]).normalized()
        v = n.cross(q[(i + 1) % m] - a).normalized()
        step = (u + v) * (CHAMFER / max(1.0 + u.dot(v), 0.35))
        top.append(a + step if turn > 0 else a - step)
    rows = [top, [a - n * CHAMFER for a in q], [a - n * t for a in q]]
    bm = bmesh.new()
    vs = [[bm.verts.new(kit.P(a)) for a in r] for r in rows]

    def put(corners, finish):
        bm.faces.new(corners).material_index = kit.SLOTS.index(finish)

    put(vs[0], kind)
    put(list(reversed(vs[2])), kind)
    for i in range(m):
        j = (i + 1) % m
        put((vs[0][i], vs[1][i], vs[1][j], vs[0][j]), "edge" if i in lit else "crease")
        put((vs[1][i], vs[2][i], vs[2][j], vs[1][j]), kind)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    kit._outward(bm)
    ob = kit._object(bm)
    ob["hollow"] = False
    p.objects.append(ob)
    p.shells.append([kit.P(a) for a in q + [a - n * t for a in q]])


def flip(pts):
    return [(-x, y, f) for x, y, f in pts]


def pair(p, pts, kind="armor", t=0.008, lit=()):
    leaf(p, pts, kind, t, lit)
    leaf(p, flip(pts), kind, t, lit)


def block(p, pts, kind):
    """A convex lump from right-side points and their mirror."""
    hull(p, list(pts) + flip(pts), kind, 0, bright=False)
    p.shells.append([kit.P(a) for a in list(pts) + flip(pts)])


def slit(p, a, b, height, out):
    """A small lit bar from a to b, on both sides; out: the way it faces."""
    a, b, out = Vector(a), Vector(b), Vector(out).normalized()
    up = out.cross(b - a).normalized()
    if up.y < 0:
        up.negate()
    up *= height / 2
    pts = [a + up * 0.55, b + up, b - up * 0.45, a - up * 0.55]
    pts += [q - out * 0.008 for q in pts]
    for side in (pts, [Vector((-q.x, q.y, q.z)) for q in pts]):
        hull(p, [tuple(q) for q in side], "inner", 0, bright=False)
        for f in p.objects[-1].data.polygons:
            if f.normal.dot(kit.P((out.x if side is pts else -out.x, out.y, out.z))) > 0.9:
                f.material_index = kit.SLOTS.index("glow")


def neck(p, w):
    """The armoured neck under the jaw: a throat scale, a long guard each side and a nape scale."""
    loft(p, [ring(-0.002, 0.022, 0.040, 0.044), ring(0.040, 0.030, 0.046, 0.052), ring(0.090, 0.036, 0.046, 0.058)], "mech", 0)
    W = lambda pts: [(x * w, y, f) for x, y, f in pts]
    pair(p, W([(0.000, 0.058, 0.070), (0.030, 0.064, 0.050), (0.026, 0.014, 0.050), (0.000, -0.006, 0.064)]), "plate2", 0.008, lit=(1, 2))
    pair(p, W([(0.040, 0.092, 0.034), (0.042, 0.090, -0.020), (0.047, 0.010, -0.030), (0.045, -0.006, 0.008), (0.044, 0.040, 0.040)]), "armor", 0.009, lit=(2, 3, 4))
    pair(p, W([(0.000, 0.080, -0.068), (0.032, 0.078, -0.058), (0.030, 0.024, -0.058), (0.000, 0.008, -0.070)]), "plate2", 0.008, lit=(1, 2))


def moved(a, x=0.0, y=0.0, f=0.0):
    return (a[0] + x, a[1] + y, a[2] + f)


def row(p, upper, lower, kind, reach, t, lip=0.006):
    """One line's row: a face plate and one long plate behind the raked cut, which runs out into a
    point. upper, lower: the row's two lines, front to back, cut at their third points. The lower
    edge stands proud over the row below."""
    top = [moved(a) for a in upper]
    low = [moved(a, lip) for a in lower]
    # Behind the cut first: it starts under the face plate.
    way = (Vector(upper[-1]) - Vector(upper[-2])).normalized()
    tip = Vector(upper[-1]) + way * reach
    rear_top = [moved(top[2], -0.007)] + top[3:]
    rear_low = [moved(low[2], -0.007)] + low[3:]
    poly = rear_top + ([(tip.x + 0.004, tip.y, tip.z)] if reach else []) + list(reversed(rear_low))
    pair(p, poly, kind, t, lit=range(len(rear_top), len(poly) - 1))
    face_top = top[:2] + [moved(top[2], 0.004)]
    face_low = low[:2] + [moved(low[2], 0.004)]
    poly = face_top + list(reversed(face_low))
    pair(p, poly, kind, t, lit=range(2, len(poly) - 1))


def mask(p, A, B, C, D, Q, E, lift, tail, reach, brow=0.016):
    """A, B, C, D: brow top, eye line, cheek edge, jaw edge, five right-side points each, front to
    back; the third is where the cut crosses. Q: the crown's centre at the cut and at the back.
    E: inner corner of the eye. lift, tail: how far each crown plate's point rises and trails.
    reach: how far the brow row's point runs past the skull."""
    under = lambda line: [moved(a, -0.011, 0.007) for a in line]  # tucked under the row above
    # Jaw, cheek, brow: lowest row first.
    row(p, under(C), D, "plate2", 0.0, 0.009)
    cheek = under(B)
    cheek[0] = E
    row(p, cheek, C, "armor", reach * 0.5, 0.010)
    # The crown: two chevrons from the side plates to the centre line, the cut carried over the top.
    for k, (i, j) in enumerate(((0, 2), (2, 4))):
        a, b = A[i], A[j]
        front = A[0] if k == 0 else moved(Q[0], 0, -0.008)
        point = (b[0] * 0.55, b[1] + lift, b[2] - tail)
        mid = A[i + 1]
        pair(p, [front, a if k == 0 else moved(a, -0.006), mid, b, point, moved(Q[k], 0, 0.002)], "armor", 0.009,
             lit=(2, 3, 4))
    row(p, A, B, "armor", reach, brow, 0.008)
    # The jaw edge: one hard rail from the chin point to the hinge.
    for i, j in ((0, 2), (2, 4)):
        a, b = D[i], D[j]
        pair(p, [moved(a, 0.007, 0.013), moved(D[i + 1], 0.009, 0.013), moved(b, 0.007, 0.015), moved(b, 0.008, -0.006),
                 moved(D[i + 1], 0.010, -0.007), moved(a, 0.008, -0.006)], "armor", 0.010, lit=(0, 1, 3, 4))
    # The back of the skull picks up the eye line and cheek edge and carries them across.
    a, b, c = A[4], B[4], C[4]
    pair(p, [(0.0, c[1] + 0.022, -0.106), moved(b, -0.006), moved(c, -0.006), (b[0] * 0.42, c[1] - 0.030, -0.090), (0.0, c[1] - 0.030, -0.100)],
         "plate2", 0.010, lit=(2, 3))
    pair(p, [(0.0, Q[1][1], -0.096), moved(a, -0.006), moved(b, -0.004), (b[0] * 0.36, b[1] - 0.022, -0.112), (0.0, b[1] - 0.022, -0.116)],
         "armor", 0.010, lit=(2, 3))


def heavy(p):
    """A battering helm: broad and low, a slab of a brow, a blunt wedge and a deep jaw."""
    block(p, [(0.050, 0.180, 0.060), (0.062, 0.182, -0.060), (0.044, 0.100, -0.084), (0.078, 0.108, -0.044),
              (0.064, 0.124, 0.076), (0.028, 0.122, 0.134), (0.026, 0.066, 0.150), (0.058, 0.070, 0.056)], "inner")
    block(p, [(0.018, 0.000, 0.156), (0.050, 0.022, 0.078), (0.072, 0.066, -0.034), (0.028, 0.094, 0.134), (0.066, 0.090, 0.028)], "mech")
    block(p, [(0.016, 0.108, 0.140), (0.026, 0.072, 0.162), (0.022, 0.040, 0.170), (0.044, 0.046, 0.120), (0.044, 0.098, 0.100),
              (0.022, -0.004, 0.160)], "plate2")
    neck(p, 1.2)
    # Chin and the blunt ram over it, meeting the face plates edge to edge.
    pair(p, [(0.000, 0.034, 0.188), (0.028, 0.038, 0.176), (0.026, -0.018, 0.176), (0.000, -0.028, 0.186)], "plate2", 0.012, lit=(1, 2))
    pair(p, [(0.000, 0.076, 0.184), (0.032, 0.072, 0.172), (0.030, 0.040, 0.180), (0.000, 0.034, 0.192)], "armor", 0.012, lit=(1, 2))
    pair(p, [(0.000, 0.119, 0.164), (0.024, 0.104, 0.158), (0.032, 0.072, 0.172), (0.000, 0.076, 0.184)], "armor", 0.011, lit=(1, 2))
    mask(p,
         A=[(0.000, 0.158, 0.139), (0.040, 0.168, 0.123), (0.062, 0.176, 0.096), (0.074, 0.184, 0.030), (0.064, 0.190, -0.048)],
         B=[(0.000, 0.117, 0.158), (0.054, 0.130, 0.126), (0.090, 0.136, 0.072), (0.108, 0.144, 0.006), (0.098, 0.152, -0.072)],
         C=[(0.030, 0.038, 0.180), (0.060, 0.054, 0.120), (0.088, 0.074, 0.040), (0.102, 0.092, -0.022), (0.092, 0.108, -0.076)],
         D=[(0.028, -0.018, 0.178), (0.054, 0.002, 0.108), (0.078, 0.032, 0.008), (0.092, 0.054, -0.040), (0.090, 0.070, -0.066)],
         Q=[(0.000, 0.196, 0.046), (0.000, 0.194, -0.074)],
         E=(0.026, 0.098, 0.160), lift=0.014, tail=0.070, reach=0.068, brow=0.022)
    slit(p, (0.026, 0.110, 0.154), (0.068, 0.125, 0.114), 0.010, (0.45, 0, 1))
    slit(p, (0.0955, 0.106, 0.058), (0.1035, 0.112, 0.028), 0.009, (1.0, 0, 0.3))


def climber(p):
    """Fast and predatory: a long hooked point, narrow jaw, a tall raked crest."""
    block(p, [(0.034, 0.184, 0.044), (0.042, 0.192, -0.056), (0.032, 0.100, -0.084), (0.056, 0.108, -0.044),
              (0.046, 0.126, 0.072), (0.020, 0.122, 0.132), (0.018, 0.068, 0.150), (0.040, 0.072, 0.054)], "inner")
    block(p, [(0.008, 0.026, 0.160), (0.032, 0.046, 0.076), (0.050, 0.078, -0.030), (0.018, 0.096, 0.130), (0.046, 0.092, 0.028)], "mech")
    block(p, [(0.012, 0.108, 0.138), (0.017, 0.072, 0.160), (0.006, 0.040, 0.172), (0.030, 0.056, 0.112), (0.034, 0.098, 0.096),
              (0.014, 0.034, 0.130)], "plate2")
    neck(p, 0.95)
    # The beak: two folds hooking down to the point.
    pair(p, [(0.000, 0.078, 0.186), (0.022, 0.070, 0.171), (0.012, 0.038, 0.182), (0.000, -0.006, 0.204)], "armor", 0.009, lit=(1, 2, 3))
    pair(p, [(0.000, 0.118, 0.162), (0.017, 0.103, 0.156), (0.022, 0.070, 0.171), (0.000, 0.078, 0.186)], "armor", 0.010, lit=(1,))
    mask(p,
         A=[(0.000, 0.156, 0.140), (0.028, 0.167, 0.125), (0.044, 0.178, 0.096), (0.054, 0.190, 0.028), (0.048, 0.200, -0.050)],
         B=[(0.000, 0.114, 0.159), (0.038, 0.130, 0.124), (0.066, 0.138, 0.070), (0.080, 0.148, 0.004), (0.072, 0.159, -0.072)],
         C=[(0.016, 0.040, 0.182), (0.042, 0.056, 0.118), (0.064, 0.075, 0.038), (0.075, 0.093, -0.024), (0.068, 0.110, -0.076)],
         D=[(0.004, -0.004, 0.198), (0.032, 0.022, 0.112), (0.054, 0.051, 0.010), (0.068, 0.072, -0.040), (0.068, 0.084, -0.062)],
         Q=[(0.000, 0.201, 0.040), (0.000, 0.208, -0.078)],
         E=(0.018, 0.098, 0.158), lift=0.026, tail=0.098, reach=0.100)
    slit(p, (0.019, 0.109, 0.152), (0.049, 0.125, 0.113), 0.009, (0.5, 0, 1))
    slit(p, (0.0695, 0.107, 0.056), (0.0755, 0.113, 0.028), 0.008, (1.0, 0, 0.3))
