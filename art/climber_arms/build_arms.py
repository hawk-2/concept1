"""Builds the climber arm parts and exports game/player/climber_arms/climber_arms.glb.

Run: blender --background --python art/climber_arms/build_arms.py

Same design and vertex colour as the cyborg bodies (kit.py is a copy of their plate kit):
R glow, G finish code, B edge light. Every part is one mesh in its own joint space; points are
written (x, y, f) with y along the part and the toe and limb lengths unchanged.
"""
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import kit

# "plated" (after --) builds the thicker set beside the first one.
PLATED = "plated" in sys.argv
OUT = os.path.abspath(os.path.join(HERE, "..", "..", "game", "player", "climber_arms", "climber_arms_plated.glb" if PLATED else "climber_arms.glb"))
# The bodies' finish codes (art_concept/v4/export.py).
CODE = {"armor": (0, 1.0, 0), "plate2": (0, 0.8, 0), "accent": (0, 0.6, 0), "steel": (0, 0.4, 0), "mech": (0, 0.2, 0), "inner": (0, 0.2, 0),
        "groove": (0, 0.0, 0), "edge": (0, 1.0, 1.0), "crease": (0, 1.0, 0.45), "glow": (1, 0.0, 0)}


def around(angle, radius, y):
    a = math.radians(angle)
    return (radius * math.sin(a), y, radius * math.cos(a))


def shell(p, angle, stations, kind="armor", t=0.012, bar=None, width=0.012):
    """A keeled armour shell round the part's axis. stations: (y, radius, half angle).
    bar: (y0, y1, side) sinks a glow bar into one facet."""
    rows = [[around(angle - h, r * 0.95, y), around(angle, r, y), around(angle + h, r * 0.95, y)] for y, r, h in stations]
    mid = (stations[0][0] + stations[-1][0]) / 2
    ob = kit.plate(p, rows, t, kind, w=0.0032, angle=62, inside=(0, mid, 0), hollow=True)
    if bar:
        y0, y1, side = bar

        def on(y):
            for (a, ra, ha), (b, rb, hb) in zip(stations, stations[1:]):
                if a <= y <= b:
                    k = (y - a) / (b - a)
                    u, v = Vector(around(angle, ra + (rb - ra) * k, y)), Vector(around(angle + side * (ha + (hb - ha) * k), (ra + (rb - ra) * k) * 0.95, y))
                    return tuple(u.lerp(v, 0.48))
            raise ValueError(y)

        n = around(angle + side * 25, 1.0, 0.0)
        kit.bar(ob, [on(y0), on(y1)], n, width, depth=0.005, rim=0.002)


def lathe(p, prof, kind="mech", n=8, axis=(0, 1, 0), at=(0, 0, 0), bright=False, kinds=None):
    a = Vector(at)
    kit.lathe(p, a, a + Vector(axis), prof, n, kind, kinds, w=0.0022 if bright else 0.0, bright=bright)


def ring(p, y, radius, height=0.006, kind="glow", n=8):
    lathe(p, [(y, radius), (y + height, radius)], kind, n)


def knuckle(p):
    """The shoulder housing: it sits on the pivot and rises over it."""
    lathe(p, [(-0.10, 0.060), (-0.05, 0.090), (0.07, 0.092), (0.12, 0.060)])
    for side in (90, -90):
        shell(p, side, [(-0.092, 0.094, 24), (-0.030, 0.126, 54), (0.085, 0.122, 52), (0.172, 0.076, 20)], bar=(-0.010, 0.100, 1))
    shell(p, 180, [(-0.085, 0.092, 24), (0.000, 0.112, 34), (0.100, 0.096, 26)], "plate2")
    shell(p, 0, [(-0.070, 0.094, 20), (0.135, 0.090, 30)])
    # An arched crest climbing over the pivot, so the arm leaves the back upwards.
    for side in (-0.052, 0.052):
        for lower, upper_ in (((0.02, -0.075, 0.05), (0.14, -0.085, 0.075)), ((0.14, -0.085, 0.075), (0.215, -0.015, 0.105))):
            (y0, f0, h0), (y1, f1, h1) = lower, upper_
            kit.hull(p, [(side + dx, y, f) for dx in (-0.016, 0.016) for y, f in ((y0, f0), (y1, f1), (y0, f0 + h0 * 0.6), (y1, f1 + h1 * 0.6))], "armor")
    # Dash booster on the crown, pointing back and up.
    aim = Vector((0, 0.78, -0.62)).normalized()
    seat = (0, 0.150, -0.045)
    lathe(p, [(0.0, 0.046), (0.040, 0.054), (0.076, 0.044)], "plate2", n=6, axis=aim, at=seat, bright=True)
    lathe(p, [(0.074, 0.050), (0.092, 0.052)], "steel", n=6, axis=aim, at=seat)
    lathe(p, [(0.090, 0.034), (0.097, 0.034)], "glow", n=6, axis=aim, at=seat)


def carrier(p):
    """Unit length from the back mount to the shoulder: the housing grows out of the mount."""
    lathe(p, [(0.0, 0.050), (0.35, 0.056), (1.0, 0.072)])
    for side in (0, 180):
        shell(p, side, [(0.04, 0.066, 26), (0.45, 0.084, 50), (1.0, 0.094, 40)])


def upper(p):
    """Rigid link, 0.69 long, from the shoulder to the elbow."""
    lathe(p, [(0.0, 0.050), (0.05, 0.068), (0.11, 0.046), (0.42, 0.046)])
    for side in (90, -90):
        shell(p, side, [(0.085, 0.066, 22), (0.160, 0.084, 56), (0.335, 0.078, 54), (0.435, 0.068, 20)], bar=(0.175, 0.315, -1))
    # Telescoping steel between dark collars.
    lathe(p, [(0.41, 0.062), (0.62, 0.062)], "steel", 8)
    lathe(p, [(0.425, 0.070), (0.452, 0.070)], )
    lathe(p, [(0.60, 0.060), (0.645, 0.076), (0.70, 0.056)])


def elbow(p):
    """Tapered housing with a shell fore and aft and a hinge disc on each side."""
    lathe(p, [(-0.105, 0.052), (-0.055, 0.084), (0.065, 0.086), (0.135, 0.064)])
    stations = [(-0.112, 0.082, 20), (-0.050, 0.121, 48), (0.050, 0.116, 48), (0.138, 0.084, 18)]
    # The one accent plate of the arm faces back.
    shell(p, 0, stations, "accent", 0.014, bar=(-0.030, 0.060, 1))
    shell(p, 180, stations, "armor", 0.014, bar=(-0.030, 0.060, -1))
    for side in (-1.0, 1.0):
        lathe(p, [(0.0, 0.064), (0.026, 0.060), (0.036, 0.046)], "plate2", axis=(side, 0, 0), at=(side * 0.082, 0, 0), bright=True)
        lathe(p, [(0.0, 0.030), (0.003, 0.030)], "glow", n=6, axis=(side, 0, 0), at=(side * 0.117, 0, 0))


def sleeve(p):
    """Outer forearm section, 0.46 long from the elbow."""
    lathe(p, [(0.08, 0.050), (0.40, 0.050)])
    for side in (90, -90):
        shell(p, side, [(0.105, 0.066, 24), (0.170, 0.082, 58), (0.350, 0.076, 52), (0.425, 0.068, 26)], bar=(0.180, 0.330, 1))
    lathe(p, [(0.385, 0.060), (0.400, 0.078), (0.440, 0.078), (0.460, 0.066)])
    ring(p, 0.418, 0.080)


def middle(p):
    """Middle telescoping section, sliding between sleeve and rod."""
    lathe(p, [(0.0, 0.064), (0.40, 0.064)], "steel", 8)
    lathe(p, [(0.385, 0.066), (0.398, 0.075), (0.448, 0.075), (0.460, 0.063)], )
    ring(p, 0.420, 0.0765, 0.005, )
    # Fore and aft, in the gaps between the sleeve's shells.
    for side in (0, 180):
        shell(p, side, [(0.040, 0.070, 16), (0.110, 0.084, 28), (0.300, 0.080, 26), (0.375, 0.072, 16)], t=0.010, bar=(0.120, 0.285, 1), width=0.009)


def rod(p):
    """Unit length inner shaft, elbow to wrist."""
    lathe(p, [(0.0, 0.060), (1.0, 0.060)], "steel", 8)
    for side, radius, half, kind in ((90, 0.0635, 30, "plate2"), (-90, 0.0635, 30, "plate2"), (0, 0.0615, 6, "glow"), (180, 0.0615, 6, "glow")):
        kit.hull(p, [around(side + a, r, y) for y in (0.0, 1.0) for a in (-half, half) for r in (0.050, radius)], kind, w=0.0, bright=False)


def wrist(p):
    """Collar and foot hub. y points away from the wall."""
    lathe(p, [(-0.035, 0.048), (-0.012, 0.084), (0.022, 0.086), (0.036, 0.062), (0.150, 0.056), (0.165, 0.050)])
    ring(p, 0.034, 0.070, 0.008)
    for side in (90, -90):
        shell(p, side, [(0.040, 0.092, 52), (0.085, 0.090, 66), (0.145, 0.066, 36)], t=0.010)


def toe(p):
    """Short strut from the hub to a toe joint. Unit length; the game stretches it."""
    lathe(p, [(0.0, 0.030), (0.82, 0.022)], n=6)
    kit.hull(p, [around(a, r, y) for y, r in ((0.15, 0.027), (0.45, 0.034), (0.80, 0.022)) for a in (45, 135, -135, -45)], "plate2", w=0.0026)
    lathe(p, [(0.86, 0.024), (1.0, 0.022)], "steel", 6)


def pad(p):
    """The blade that lies on the wall, joint to claw point. Unit length; thick and flat.
    y runs along the toe, f is away from the wall."""
    def section(y, half_wide, half_high):
        return [(x, y, f) for x, f in ((-half_wide, 0.0), (-half_wide * 0.55, half_high), (half_wide * 0.55, half_high),
                                       (half_wide, 0.0), (half_wide * 0.55, -half_high), (-half_wide * 0.55, -half_high))]
    kit.loft(p, [section(0.0, 0.026, 0.022), section(0.14, 0.033, 0.024), section(0.50, 0.026, 0.017)], "armor", w=0.0024, angle=50, bright=True)
    lathe(p, [(0.46, 0.015), (0.56, 0.015)], "glow", 4)
    kit.loft(p, [section(0.52, 0.022, 0.013), section(0.78, 0.013, 0.008), section(1.0, 0.0012, 0.0012)], "steel", w=0.0, bright=False)


def crisp(me):
    """Parts without a chamfer keep a hard edge at their facets."""
    bm = bmesh.new()
    bm.from_mesh(me)
    soft = {kit.SLOTS.index(k) for k in ("edge", "crease")}
    for e in bm.edges:
        if len(e.link_faces) == 2 and not {f.material_index for f in e.link_faces} & soft \
                and e.calc_face_angle(0.0) > math.radians(40):
            e.smooth = False
    bm.to_mesh(me)
    bm.free()


def paint(ob):
    me = ob.data
    crisp(me)
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    values = np.zeros((len(me.loops), 4), dtype=np.float32)
    for f in me.polygons:
        values[f.loop_start:f.loop_start + f.loop_total] = (*CODE[kit.SLOTS[f.material_index]], 1.0)
    layer.data.foreach_set("color", values.ravel())
    me.color_attributes.active_color = layer
    me.color_attributes.render_color_index = 0


def plate_arms():
    """Angular plates where the first set left the core bare, fore and aft. Nothing reaches past the first set's
    widest housings: the solver clears walls and body by those."""
    sys.path.append(os.path.join(HERE, "..", "cyborg"))
    from plated import facet

    def lay(name, angle, y0, y1, r, half, kind="armor", cut=0.03):
        """A six-cornered plate round the part's axis, ridged along the middle."""
        pts = [around(angle + a, r, y) for a, y in ((-half, y0 + cut), (0, y0), (half, y0 + cut), (half, y1 - cut), (0, y1), (-half, y1 - cut))]
        facet(kit.PARTS[name], pts, around(angle, 1.0, 0.0), 0.014, kind, keel=0.006)

    for angle, kind in ((0, "armor"), (180, "plate2")):
        lay("Upper", angle, 0.110, 0.400, 0.046, 40, kind)
        lay("Sleeve", angle, 0.105, 0.375, 0.056, 38, kind)
        lay("Elbow", angle, -0.060, 0.070, 0.098, 26, kind)
    for side in (90, -90):
        lay("Knuckle", side, -0.020, 0.115, 0.104, 30, "plate2")


def main():
    kit.reset()
    for make in (knuckle, carrier, upper, elbow, sleeve, middle, rod, wrist, toe, pad):
        make(kit.part(make.__name__.capitalize(), None, (0, 0, 0)))
    if PLATED:
        plate_arms()
    obs = kit.assemble()
    total = 0
    for name, ob in obs.items():
        kit.soften(ob)
        paint(ob)
        count = kit.triangles(ob)
        total += count * (3 if name in ("Toe", "Pad") else 1)
        print("PART %-8s %4d tris %s" % (name, count, [round(v, 3) for v in ob.dimensions]))
    print("BOTH ARMS %d triangles" % (total * 2))
    bpy.ops.object.select_all(action="DESELECT")
    for ob in obs.values():
        ob.data.materials.clear()
        ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_materials="NONE", export_apply=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True,
                              export_texcoords=False, export_tangents=False, export_animations=False)


main()
