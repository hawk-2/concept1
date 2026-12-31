"""Hard-surface kit: closed low-poly plates with real chamfers, slots and grooves.

Points are written (x, y, f): x to the player's right, y up, f forward. Only the right side is
modelled; the left is its mirror. Finish is chosen per face by material slot and ends up in the
vertex colour, so every edge is as clean as the triangle that draws it.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# slot: preview colour
KINDS = {
    "armor": (0.075, 0.078, 0.088), "plate2": (0.040, 0.042, 0.048), "accent": (0.30, 0.012, 0.016),
    "edge": (0.55, 0.57, 0.62), "crease": (0.17, 0.175, 0.19), "mech": (0.030, 0.031, 0.034), "steel": (0.30, 0.31, 0.33),
    "glow": (1.0, 0.03, 0.02), "groove": (0.006, 0.006, 0.007), "inner": (0.02, 0.02, 0.022),
}
SLOTS = list(KINDS)
MATS = {}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    for k, c in KINDS.items():
        m = bpy.data.materials.new(k)
        m.diffuse_color = (*c, 1.0)
        m.metallic, m.roughness = 0.0, 0.45
        MATS[k] = m


def P(p):
    """Author space to Blender space."""
    return Vector((p[0], p[2], p[1]))


class Part:
    def __init__(self, name, parent, pivot, rest=(0, 0, 0), absolute=False):
        # pivot is relative to the parent's pivot; absolute parts are drawn in body space.
        self.name, self.parent, self.pivot, self.rest = name, parent, pivot, rest
        self.absolute = absolute
        self.objects, self.shells = [], []


PARTS = {}
# Parts whose plates lie on a solid core: their backs are never seen and get dropped.
CLOSED = {"Abdomen", "Chest", "UpperArm", "Thigh", "Shin", "Foot", "Pack", "Booster"}


def part(name, parent, pivot, rest=(0, 0, 0), absolute=False):
    PARTS[name] = Part(name, parent, pivot, rest, absolute)
    return PARTS[name]


def world_pivot(p):
    at = Vector(p.pivot)
    while p.parent:
        p = PARTS[p.parent]
        at += Vector(p.pivot)
    return at


# ---------------- helpers for point lists ----------------
def sym(rows):
    """Right-half rows, centre first, to full rows. A centre point at x = 0 is shared."""
    out = []
    for r in rows:
        left = [(-x, y, f) for x, y, f in reversed(r) if abs(x) > 1e-5]
        out.append(left + list(r))
    return out


def flipx(rows):
    return [[(-x, y, f) for x, y, f in reversed(r)] for r in rows]


def shift(rows, d):
    return [[(x + d[0], y + d[1], f + d[2]) for x, y, f in r] for r in rows]


def scale(rows, s, about=(0, 0, 0)):
    s = (s, s, s) if isinstance(s, (int, float)) else s
    return [[tuple(about[i] + (p[i] - about[i]) * s[i] for i in range(3)) for p in r] for r in rows]


def ring(y, w, ff, fb, cx=0.0, cf=0.0, shape="oct", keel=0.0):
    """One closed faceted cross-section, clockwise from the front centre."""
    if shape == "oct":
        t = [(0.0, 1.0 + keel), (0.62, 0.86), (1.0, 0.30), (1.0, -0.35), (0.60, -0.90), (0.0, -1.0),
             (-0.60, -0.90), (-1.0, -0.35), (-1.0, 0.30), (-0.62, 0.86)]
    elif shape == "hex":
        t = [(0.55, 1.0), (1.0, 0.0), (0.55, -1.0), (-0.55, -1.0), (-1.0, 0.0), (-0.55, 1.0)]
    else:
        n = int(shape)
        t = [(math.sin(math.tau * i / n), math.cos(math.tau * i / n)) for i in range(n)]
    return [(cx + a * w, y, cf + (b * ff if b > 0 else b * fb)) for a, b in t]


# ---------------- solids ----------------
def _outward(bm):
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    if bm.calc_volume(signed=True) < 0:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))


def _object(bm, name="p"):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for k in SLOTS:
        me.materials.append(MATS[k])
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def _bevel(bm, width, angle, bright=True, cross=None, cross_angle=42):
    edges = []
    for e in bm.edges:
        if len(e.link_faces) != 2:
            continue
        a, b = e.link_faces
        if a.material_index == INNER and b.material_index == INNER:
            continue
        limit = angle
        if cross and frozenset(tuple(round(c, 5) for c in v.co) for v in e.verts) in cross:
            limit = cross_angle
        if math.degrees(a.normal.angle(b.normal, 0.0)) > limit:
            edges.append(e)
    if edges and width > 0:
        bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=1, profile=0.5,
                        affect="EDGES", clamp_overlap=True, material=SLOTS.index("edge" if bright is True else bright) if bright else -1)
    if bright is not True:
        return
    # Outer rims stay bright; folds inside a plate get a quieter line.
    bm.normal_update()
    quiet = []
    for f in bm.faces:
        if f.material_index != SLOTS.index("edge") or len(f.edges) != 4:
            continue
        e = sorted(f.edges, key=lambda e: -e.calc_length())[:2]
        n = [g.normal for d in e for g in d.link_faces if g is not f]
        if len(n) == 2 and math.degrees(n[0].angle(n[1], 0.0)) < 58:
            quiet.append(f)
    for f in quiet:
        f.material_index = SLOTS.index("crease")


INNER = SLOTS.index("inner")


def _finish(p, bm, kind, width, angle, bright, hollow, cross=None):
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.0002)
    bmesh.ops.dissolve_degenerate(bm, dist=0.0002, edges=list(bm.edges))
    bm.normal_update()
    _bevel(bm, width, angle, bright, cross)
    ob = _object(bm)
    ob["hollow"] = hollow
    p.objects.append(ob)
    return ob


def plate(p, rows, t=0.010, kind="armor", w=0.0028, angle=17, inside=None, bright=True, hollow=None, folds=False):
    """A plate from a grid of outer points, thickened inward. Rows may pinch to a point."""
    hollow = p.name.rstrip('LR') in CLOSED if hollow is None else hollow
    g = [[P(q) for q in r] for r in rows]
    nr, nc = len(g), len(g[0])
    assert all(len(r) == nc for r in g), "uneven rows"
    norm = [[Vector() for _ in range(nc)] for _ in range(nr)]
    mid = sum((q for r in g for q in r), Vector()) / (nr * nc)
    core = P(inside) if inside else None
    total = 0.0
    for i in range(nr - 1):
        for j in range(nc - 1):
            a, b, c, d = g[i][j], g[i][j + 1], g[i + 1][j + 1], g[i + 1][j]
            n = (c - a).cross(d - b)
            ref = core if core else Vector((0, 0, mid.z))
            total += n.dot((a + b + c + d) / 4 - ref)
            m = n.normalized() if n.length > 1e-12 else n
            for u, v in ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)):
                norm[u][v] += m
    sign = 1.0 if total > 0 else -1.0
    # Pinched points share one normal, so the back stays closed too.
    share = {}
    for i in range(nr):
        for j in range(nc):
            share.setdefault(tuple(round(c, 5) for c in g[i][j]), []).append((i, j))
    bm = bmesh.new()
    top, low = {}, {}
    for key, cells in share.items():
        n = sum((norm[i][j] for i, j in cells), Vector())
        n = n.normalized() * sign if n.length > 1e-9 else Vector((0, 0, 1))
        i, j = cells[0]
        a, b = bm.verts.new(g[i][j]), bm.verts.new(g[i][j] - n * t)
        for c in cells:
            top[c], low[c] = a, b
    slot = SLOTS.index(kind)

    def quad(vs, m):
        vs = [v for k, v in enumerate(vs) if v is not vs[k - 1]]
        if len(vs) > 2:
            try:
                bm.faces.new(vs).material_index = m
            except ValueError:
                pass

    for i in range(nr - 1):
        for j in range(nc - 1):
            q = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
            quad([top[c] for c in q], slot)
            quad([low[c] for c in reversed(q)], INNER)
    key = lambda c: tuple(round(q, 5) for q in g[c[0]][c[1]])
    cross = {frozenset((key((i, j)), key((i, j + 1)))) for i in range(1, nr - 1) for j in range(nc - 1)} if folds is False else None
    rim = [(0, j) for j in range(nc)] + [(i, nc - 1) for i in range(1, nr)]
    rim += [(nr - 1, j) for j in range(nc - 2, -1, -1)] + [(i, 0) for i in range(nr - 2, 0, -1)]
    for a, b in zip(rim, rim[1:] + rim[:1]):
        quad([top[b], top[a], low[a], low[b]], slot)
    _outward(bm)
    return _finish(p, bm, kind, w, angle, bright, hollow, cross)


def loft(p, rows, kind="mech", w=0.002, angle=30, bright=False, caps=True, kinds=None):
    """A closed tube through rings with equal point counts. kinds overrides the finish per band."""
    bm = bmesh.new()
    vs = [[bm.verts.new(P(q)) for q in r] for r in rows]
    n = len(vs[0])
    for i, (a, b) in enumerate(zip(vs, vs[1:])):
        for j in range(n):
            f = bm.faces.new((a[j], a[(j + 1) % n], b[(j + 1) % n], b[j]))
            f.material_index = SLOTS.index(kinds[i] if kinds else kind)
    if caps:
        for r, k in ((vs[0], 0), (vs[-1], -1)):
            bm.faces.new(r).material_index = SLOTS.index(kinds[k] if kinds else kind)
    _outward(bm)
    return _finish(p, bm, kind, w, angle, bright, False)


def hull(p, points, kind="armor", w=0.0028, angle=17, bright=True):
    bm = bmesh.new()
    vs = [bm.verts.new(P(q)) for q in points]
    out = bmesh.ops.convex_hull(bm, input=vs)
    junk = list({g for g in out["geom_interior"] + out["geom_unused"] if isinstance(g, bmesh.types.BMVert)})
    bmesh.ops.delete(bm, geom=junk, context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(2), verts=list(bm.verts), edges=list(bm.edges))
    for f in bm.faces:
        f.material_index = SLOTS.index(kind)
    _outward(bm)
    return _finish(p, bm, kind, w, angle, bright, False)


def tube(p, a, b, r, r2=None, n=12, kind="mech", w=0.002, bright=False):
    """A cylinder or cone between two points."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    s = d.orthogonal().normalized()
    u = d.cross(s)
    r2 = r if r2 is None else r2
    mk = lambda c, rr: [tuple(c + (s * math.cos(math.tau * i / n) + u * math.sin(math.tau * i / n)) * rr) for i in range(n)]
    return loft(p, [mk(a, r), mk(b, r2)], kind, w, 40, bright)


def lathe(p, a, b, prof, n=12, kind="mech", kinds=None, w=0.0015, bright=False):
    """prof: (distance along a to b, radius)."""
    a, d = Vector(a), (Vector(b) - Vector(a)).normalized()
    s = d.orthogonal().normalized()
    u = d.cross(s)
    rows = [[tuple(a + d * z + (s * math.cos(math.tau * i / n) + u * math.sin(math.tau * i / n)) * max(r, 0.0004))
             for i in range(n)] for z, r in prof]
    return loft(p, rows, kind, w, 40, bright, kinds=kinds)


def blade(p, outline, n, t, inset=0.35, kind="armor", w=0.0024, bright=True, spine=None):
    """A flat blade: thick along the middle, thin at the edge. n is the flat's normal."""
    pts = [Vector(q) for q in outline]
    n = Vector(n).normalized()
    mid = sum(pts, Vector()) / len(pts) if spine is None else None
    bm = bmesh.new()
    slot = SLOTS.index(kind)

    def centre(q):
        if mid is not None:
            return q.lerp(mid, inset)
        a, b = Vector(spine[0]), Vector(spine[1])
        k = max(0.0, min(1.0, (q - a).dot(b - a) / (b - a).length_squared))
        return q.lerp(a + (b - a) * k, inset)

    e1 = [bm.verts.new(P(q + n * 0.0012)) for q in pts]
    e2 = [bm.verts.new(P(q - n * 0.0012)) for q in pts]
    c1 = [bm.verts.new(P(centre(q) + n * t / 2)) for q in pts]
    c2 = [bm.verts.new(P(centre(q) - n * t / 2)) for q in pts]
    m = len(pts)
    for i in range(m):
        j = (i + 1) % m
        for q in ((e1[i], e1[j], c1[j], c1[i]), (e2[j], e2[i], c2[i], c2[j])):
            bm.faces.new(q).material_index = slot
        bm.faces.new((e2[i], e2[j], e1[j], e1[i])).material_index = SLOTS.index("edge") if bright else slot
    bm.faces.new(c1).material_index = slot
    bm.faces.new(list(reversed(c2))).material_index = slot
    _outward(bm)
    return _finish(p, bm, kind, w, 14, bright, False)


# ---------------- cuts ----------------
def _tree(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    tree = BVHTree.FromBMesh(bm)
    bm.free()
    return tree


def _hit(tree, q, n):
    at, normal, _, _ = tree.ray_cast(q + n * 0.12, -n, 0.24)
    if at is None or normal.dot(n) < 0.15:
        at, normal, _, _ = tree.find_nearest(q)
    return at, normal


def _cut(ob, cutter):
    whole = ob.data.copy()
    before = len(whole.polygons)
    for solver in ("EXACT", "MANIFOLD", "FLOAT"):
        mod = ob.modifiers.new("cut", "BOOLEAN")
        mod.operation, mod.object, mod.solver = "DIFFERENCE", cutter, solver
        mod.material_mode = "TRANSFER"
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
        size = [max(v.co[k] for v in ob.data.vertices) - min(v.co[k] for v in ob.data.vertices) for k in range(3)] if ob.data.vertices else [0] * 3
        want = [max(v.co[k] for v in whole.vertices) - min(v.co[k] for v in whole.vertices) for k in range(3)]
        if all(abs(a - b) < 0.004 for a, b in zip(size, want)) and len(ob.data.polygons) > before:
            break
        ob.data = whole.copy()
    else:
        print("WARN cut failed", before, [round(w, 3) for w in want])
    me = cutter.data
    bpy.data.objects.remove(cutter)
    bpy.data.meshes.remove(me)


def slot(ob, pts, n, depth=0.006, rim=0.0032, floor="glow", wall="edge"):
    """A sunk window with a sloped bright rim. pts lie near the surface; n points out of it."""
    n = P(n).normalized()
    tree = _tree(ob)
    base = [P(q) for q in pts]
    mid = sum(base, Vector()) / len(base)
    # Outward offset of the outline, mitred.
    area = sum((a - mid).cross(b - mid).dot(n) for a, b in zip(base, base[1:] + base[:1]))
    turn = 1.0 if area > 0 else -1.0
    outs = []
    for i, q in enumerate(base):
        d1, d2 = (q - base[i - 1]).normalized(), (base[(i + 1) % len(base)] - q).normalized()
        o1, o2 = d1.cross(n) * turn, d2.cross(n) * turn
        o = o1 + o2
        outs.append(o / max(o.dot(o1), 0.45) if o.length > 1e-6 else o1)
    at = [_hit(tree, q, n)[0] for q in base]
    bm = bmesh.new()
    h = min(0.014, depth * 2.2)
    k = h / depth
    top = [bm.verts.new(a + o * rim * (1 + k) + n * h) for a, o in zip(at, outs)]
    low = [bm.verts.new(a - n * depth) for a in at]
    m = len(base)
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((top[i], top[j], low[j], low[i])).material_index = SLOTS.index(wall)
    bm.faces.new(top).material_index = SLOTS.index(wall)
    bm.faces.new(low).material_index = SLOTS.index(floor)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    _outward(bm)
    _cut(ob, _object(bm, "cutter"))


def strip(path, n, w, slant=0.5, taper=1.0):
    """Outline of a bent bar of constant width along a path; slanted ends."""
    n = Vector(n).normalized()
    pts = [Vector(q) for q in path]
    one, two = [], []
    m = len(pts)
    for i, q in enumerate(pts):
        d1 = (q - pts[i - 1]).normalized() if i else (pts[1] - q).normalized()
        d2 = (pts[i + 1] - q).normalized() if i < m - 1 else d1
        s1, s2 = d1.cross(n).normalized(), d2.cross(n).normalized()
        a = s1 + s2
        a = a / max(a.dot(s1), 0.6) * (w / 2) * (1.0 + (taper - 1.0) * i / (m - 1))
        k = d1 * (slant * w / 2) if i in (0, m - 1) else Vector()
        one.append(tuple(q + a + k))
        two.append(tuple(q - a - k))
    return one + two[::-1]


def bar(ob, path, n, w, depth=0.006, rim=0.0026, slant=0.5, taper=1.0, floor="glow", wall="edge"):
    slot(ob, strip(path, n, w, slant, taper), n, depth, rim, floor, wall)


def groove(ob, pts, n, width=0.0024, depth=0.0022, kind="groove", step=0.032):
    """A fine engraved line following the surface through the points."""
    n = P(n).normalized()
    tree = _tree(ob)
    pts = [P(q) for q in pts]
    path = []
    for a, b in zip(pts, pts[1:]):
        m = max(1, math.ceil((b - a).length / step))
        path += [a.lerp(b, i / m) for i in range(m)]
    path.append(pts[-1])
    hits = [_hit(tree, q, n) for q in path]
    at = [h[0] for h in hits]
    bm = bmesh.new()
    rings = []
    h = 0.003
    ways = []
    for i in range(len(hits)):
        # Cut square to the surface, not to the drawing direction.
        near = [hits[k][1] for k in (i - 1, i, i + 1) if 0 <= k < len(hits)]
        ways.append(sum((m for m in near if m.dot(n) > 0.1), n * 0.01).normalized())
    for i, a in enumerate(at):
        n = ways[i]
        d1 = (a - at[i - 1]).normalized() if i else (at[1] - a).normalized()
        d2 = (at[i + 1] - a).normalized() if i < len(at) - 1 else d1
        s1, s2 = d1.cross(n).normalized(), d2.cross(n).normalized()
        s = s1 + s2
        s = s / max(s.dot(s1), 0.5)
        half = width / 2 * (1 + h / depth)
        rings.append([bm.verts.new(a + s * half + n * h), bm.verts.new(a - s * half + n * h), bm.verts.new(a - n * depth)])
    for a, b in zip(rings, rings[1:]):
        for i in range(3):
            j = (i + 1) % 3
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    for f in bm.faces:
        f.material_index = SLOTS.index(kind)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    _outward(bm)
    _cut(ob, _object(bm, "cutter"))


# ---------------- assembly ----------------
def mirror_parts():
    """Every part ending in R gets its L twin."""
    for name in [n for n in PARTS if n.endswith("R")]:
        a = PARTS[name]
        parent = a.parent[:-1] + "L" if a.parent and a.parent.endswith("R") else a.parent
        r = a.rest
        b = Part(name[:-1] + "L", parent, (-a.pivot[0], a.pivot[1], a.pivot[2]), (r[0], -r[1], -r[2]), a.absolute)
        PARTS[b.name] = b
        for ob in a.objects:
            b.objects.append(mirrored(ob))


def mirrored(ob):
    me = ob.data.copy()
    me.transform(Matrix.Scale(-1, 4, Vector((1, 0, 0))))
    me.flip_normals()
    twin = bpy.data.objects.new(ob.name, me)
    twin["hollow"] = ob.get("hollow", False)
    bpy.context.scene.collection.objects.link(twin)
    return twin


def both(p, make):
    """Run make(p) for the right side of a central part and add its mirror image."""
    first = len(p.objects)
    make(p)
    p.objects += [mirrored(o) for o in p.objects[first:]]


def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = ob.data.name = name
    return ob


def drop_inner(ob):
    """Remove plate backs nobody can see."""
    if not ob.get("hollow"):
        return
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == INNER], context="FACES")
    bm.to_mesh(ob.data)
    bm.free()


def local_matrix(p):
    """Author pivot plus rest rotation (degrees about x, y up, forward) in Blender space."""
    rx, ry, rf = (math.radians(a) for a in p.rest)
    # x: positive lifts a hanging limb forward. ry: about up. rf: positive swings it to the right.
    r = Matrix.Rotation(-ry, 4, "Z") @ Matrix.Rotation(rf, 4, "Y").inverted() @ Matrix.Rotation(rx, 4, "X")
    return Matrix.Translation(P(p.pivot)) @ r


def assemble(only=None):
    """Join each part's pieces and place them in the hierarchy. Returns name -> object."""
    out = {}
    for name, p in PARTS.items():
        if only and name not in only:
            for o in p.objects:
                bpy.data.objects.remove(o)
            continue
        if p.objects:
            for o in p.objects:
                drop_inner(o)
            ob = join(p.objects, name)
            if p.absolute:
                ob.data.transform(Matrix.Translation(-P(world_pivot(p))))
        else:
            ob = bpy.data.objects.new(name, None)
            bpy.context.scene.collection.objects.link(ob)
        out[name] = ob
    for name, ob in out.items():
        p = PARTS[name]
        if p.parent in out:
            ob.parent = out[p.parent]
            ob.matrix_parent_inverse = Matrix.Identity(4)
            ob.matrix_basis = local_matrix(p)
        else:
            ob.matrix_basis = Matrix.Translation(P(world_pivot(p)))
    bpy.context.view_layer.update()
    return out


def soften(ob):
    """Face-weighted normals: flat facets, soft chamfers."""
    ob.data.shade_smooth()
    # Cuts shade on their own, so a groove never smears the facet around it.
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    own = {SLOTS.index(k) for k in ("groove", "glow")}
    for e in bm.edges:
        m = {f.material_index for f in e.link_faces}
        if len(m) > 1 and m & own:
            e.smooth = False
    bm.to_mesh(ob.data)
    bm.free()
    mod = ob.modifiers.new("normals", "WEIGHTED_NORMAL")
    mod.weight, mod.keep_sharp, mod.thresh = 100, True, 0.01


def triangles(ob):
    return sum(len(f.vertices) - 2 for f in ob.data.polygons) if ob.type == "MESH" else 0
