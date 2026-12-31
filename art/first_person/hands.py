"""First-person hands and the two forearms, on the joints of game/combat/hands/rigid_hand.gd.

Frame: +Y toward the fingertips, +Z (d) out of the back of the hand, thumb at -X on the right hand,
wrist at the origin. Only the right side is modelled.
"""
import math

from mathutils import Vector

import hand as shared
import kit
from hand import FINGERS, G, H, KNUCKLES, LENGTHS
from kit import Part, bar, groove, hull, lathe, loft, mirrored, plate, slot, tube

TIPS = [0.0215, 0.0235, 0.0215, 0.0185, 0.0225]
UP = (0, 0, -1)


def bone_size(i, k):
    w = (0.0092, 0.0084, 0.0076)[k] * (1.10 if i == 4 else 0.92 if i == 3 else 1.0)
    return w, (0.0106, 0.0096, 0.0086)[k]


def segment(p, i, k):
    """One finger bone: dark core and pad, joint drum with steel pins, and an armour cap that hoods the joint."""
    length = (*LENGTHS[i], TIPS[i])[k]
    w, h = bone_size(i, k)
    tip = k == 2
    r = 0.0066 - 0.0005 * k
    n = 0.70 if tip else 0.90
    e = length if tip else length - 0.0032
    # Joint: waisted drum, a pin head on each side.
    lathe(p, H(-w * 0.90, 0, -0.0008), H(w, 0, -0.0008), [(0, r * 0.90), (w * 0.30, r), (w * 1.50, r), (w * 1.80, r * 0.90)], 8, "mech", w=0)
    for s in (-1, 1):
        lathe(p, H(s * w * 0.88, 0, -0.0008), H(s, 0, -0.0008), [(0, r * 0.58), (w * 0.13, r * 0.50)], 6, "steel", w=0)
    # Core, slimmer than the cap, and the pad that touches the weapon.
    hull(p, [H(s * w * a, y, d) for s in (-1, 1) for a, y, d in
             ((0.74, 0.002, -h * 0.50), (0.74, 0.002, h * 0.40), (0.74 * n, e * 0.98, -h * 0.45), (0.74 * n, e * 0.98, h * 0.20))], "mech", 0, bright=False)
    hull(p, [H(s * w * a, y, d) for s in (-1, 1) for a, y, d in
             ((0.80, 0.0055, -h * 0.46), (0.60, 0.0065, -h * 0.82), (0.80 * n, e * 0.90, -h * 0.42), (0.58 * n, e * 0.84, -h * (0.70 if tip else 0.82)))],
         "plate2", 0.0006, 24, bright=False)
    # Cap: cheeks, shoulders and a flat top; its back edge covers the drum.
    b = -0.0022 if k else 0.0045
    if tip:
        rows = [[(-1.0, 0.0030, -0.0005), (-0.92, 0.0010, h * 0.60), (-0.40, b, h), (0.40, b, h), (0.92, 0.0010, h * 0.60), (1.0, 0.0030, -0.0005)],
                [(-0.96, e * 0.62, -0.0010), (-0.86, e * 0.62, h * 0.50), (-0.38, e * 0.62, h * 0.86), (0.38, e * 0.62, h * 0.86), (0.86, e * 0.62, h * 0.50), (0.96, e * 0.62, -0.0010)],
                [(-0.56, e * 0.98, -0.0022), (-0.50, e * 1.00, h * 0.08), (-0.26, e * 1.02, h * 0.22), (0.26, e * 1.02, h * 0.22), (0.50, e * 1.00, h * 0.08), (0.56, e * 0.98, -0.0022)]]
    else:
        rows = [[(-1.0, max(b, 0) + 0.0040, -0.0012), (-0.94, b + 0.0020, h * 0.58), (-0.42, b, h * 1.02), (0.42, b, h * 1.02), (0.94, b + 0.0020, h * 0.58), (1.0, max(b, 0) + 0.0040, -0.0012)],
                [(-0.99, length * 0.55, -0.0030), (-0.92, length * 0.55, h * 0.56), (-0.42, length * 0.55, h * 1.04), (0.42, length * 0.55, h * 1.04), (0.92, length * 0.55, h * 0.56), (0.99, length * 0.55, -0.0030)],
                [(-0.90, e - 0.0050, -0.0010), (-0.84, e - 0.0022, h * 0.50), (-0.36, e, h * 0.90), (0.36, e, h * 0.90), (0.84, e - 0.0022, h * 0.50), (0.90, e - 0.0050, -0.0010)]]
    plate(p, G([[(a * w, y, d) for a, y, d in r] for r in rows]), 0.0022, "armor", 0.00075, 24, inside=H(0, length / 2, -0.002), hollow=True)
    # A second, smaller scale on the long bones.
    if k == 0:
        t = 1.02 * h
        plate(p, G([[(0, 0.0075, t + 0.0008)] * 3, [(-0.44 * w, 0.0125, t + 0.0012), (0, 0.0115, t + 0.0022), (0.44 * w, 0.0125, t + 0.0012)],
                    [(-0.36 * w, e - 0.0050, t * 0.94 + 0.0010), (0, e - 0.0025, t * 0.94 + 0.0020), (0.36 * w, e - 0.0050, t * 0.94 + 0.0010)]]),
              0.0022, "plate2" if i < 4 else "accent", 0.0005, 24, inside=H(0, length / 2, -0.002), hollow=True)


def palm(p, heavy):
    # Wrist: a ball of stacked rings, so it looks right however the forearm turns.
    R, prof, bands = 0.0200, [], []
    for j in range(5):
        for t, k in ((-0.30, 1.0), (0.18, 1.0), (0.22, 0.86), (0.66, 0.86)):
            a = math.pi * (j + 0.75 + t) / 5.6
            prof.append((R - R * math.cos(a) * 0.98, R * math.sin(a) * k))
            bands.append("plate2" if k == 1.0 and t < 0 else "mech")
    lathe(p, H(0, -R, 0), H(0, 1, 0), prof, 12, "mech", kinds=bands[:-1], w=0)
    # Inner hand.
    hull(p, [H(s * x, y, d) for s in (-1, 1) for x, y, d in
             ((0.0200, 0.010, -0.0125), (0.0205, 0.010, 0.0085), (0.0345, 0.030, -0.0150), (0.0360, 0.034, 0.0060), (0.0385, 0.058, 0.0045), (0.0360, 0.061, -0.0115))],
         "mech", 0.0014, 20, bright=False)
    # Pads.
    hull(p, [H(x, y, d) for x, y, d in ((-0.037, 0.020, -0.008), (-0.037, 0.040, -0.010), (-0.009, 0.050, -0.014), (-0.007, 0.013, -0.013),
                                       (-0.033, 0.022, -0.0185), (-0.032, 0.038, -0.0195), (-0.012, 0.044, -0.0205), (-0.011, 0.017, -0.0200))], "plate2", 0.0010, 20, bright=False)
    hull(p, [H(x, y, d) for x, y, d in ((0.005, 0.014, -0.012), (0.033, 0.020, -0.011), (0.037, 0.050, -0.009), (0.006, 0.052, -0.012),
                                       (0.009, 0.018, -0.0190), (0.029, 0.024, -0.0180), (0.031, 0.046, -0.0170), (0.009, 0.048, -0.0190))], "plate2", 0.0010, 20, bright=False)
    # Tendon rods from under the back plate to each knuckle.
    for x, y, _ in KNUCKLES[:4]:
        tube(p, H(x * 0.72, 0.036, 0.0120), H(x, y - 0.002, 0.0085), 0.0022, n=6, kind="steel", w=0)
    # Lower layer: wings that wrap the edge of the hand.
    for s in (-1, 1):
        a = 1.0 if s < 0 else 0.94
        plate(p, G([[(s * x * a, y, d) for x, y, d in r] for r in (
            [(0.0070, 0.0110, 0.0150), (0.0200, 0.0110, 0.0125), (0.0270, 0.0150, 0.0010)],
            [(0.0100, 0.0300, 0.0175), (0.0290, 0.0290, 0.0135), (0.0415, 0.0320, -0.0005)],
            [(0.0100, 0.0500, 0.0165), (0.0300, 0.0475, 0.0130), (0.0425, 0.0440, 0.0000)])]), 0.0036, "armor", 0.0010, 20, inside=H(0, 0.03, -0.02), hollow=True)
    # Upper layer: the crest with the glow bar. Heavy: broad with a step. Climber: a narrow blade.
    if heavy:
        c = plate(p, G([
            [(-0.0080, 0.0040, 0.0165), (-0.0045, 0.0015, 0.0200), (0.0045, 0.0015, 0.0200), (0.0080, 0.0040, 0.0165)],
            [(-0.0190, 0.0220, 0.0185), (-0.0095, 0.0220, 0.0225), (0.0095, 0.0220, 0.0225), (0.0190, 0.0220, 0.0185)],
            [(-0.0225, 0.0440, 0.0175), (-0.0105, 0.0520, 0.0205), (0.0105, 0.0520, 0.0205), (0.0225, 0.0440, 0.0175)]]), 0.0042, "armor", 0.0011, inside=H(0, 0.03, -0.03), hollow=True)
        bar(c, [H(-0.0050, 0.0120, 0.021), H(-0.0050, 0.0260, 0.022), H(-0.0015, 0.0340, 0.022), H(-0.0015, 0.0455, 0.021)], UP, 0.0034, 0.0022, 0.0008, slant=0.6)
        groove(c, [H(0.0052, 0.0100, 0.02), H(0.0052, 0.0300, 0.02), H(0.0082, 0.0370, 0.02), H(0.0082, 0.0480, 0.02)], UP, 0.0009, 0.0008, step=0.008)
    else:
        c = plate(p, G([
            [(-0.0030, -0.0030, 0.0185), (0.0, -0.0040, 0.0195), (0.0030, -0.0030, 0.0185)],
            [(-0.0145, 0.0220, 0.0185), (0.0, 0.0200, 0.0235), (0.0145, 0.0220, 0.0185)],
            [(-0.0170, 0.0420, 0.0175), (0.0, 0.0560, 0.0205), (0.0170, 0.0420, 0.0175)]]), 0.0040, "armor", 0.0010, inside=H(0, 0.03, -0.03), hollow=True)
        for s in (-1, 1):
            bar(c, [H(s * 0.0070, 0.0220, 0.02), H(s * 0.0080, 0.0420, 0.02)], (s * 0.27, 0, -0.96), 0.0028, 0.0020, 0.0007, slant=0.6)
    # Knuckles: a faceted cap over each root joint.
    for i, (x, y, _) in enumerate(KNUCKLES[:4]):
        w = 0.0100 if i < 3 else 0.0092
        plate(p, G([[(x + a * w, y + b, d) for a, b, d in r] for r in (
            [(-0.90, -0.0110, 0.0060), (-0.45, -0.0130, 0.0150), (0.45, -0.0130, 0.0150), (0.90, -0.0110, 0.0060)],
            [(-0.98, -0.0030, 0.0055), (-0.52, -0.0040, 0.0160), (0.52, -0.0040, 0.0160), (0.98, -0.0030, 0.0055)],
            [(-0.86, 0.0035, 0.0050), (-0.44, 0.0055, 0.0128), (0.44, 0.0055, 0.0128), (0.86, 0.0035, 0.0050)])]),
            0.0024, "armor", 0.0008, 20, inside=H(x, y - 0.004, 0), hollow=True)
    # One broad plate over all four knuckles.
    plate(p, G([
        [(-0.0410, 0.0470, 0.0155), (-0.0200, 0.0450, 0.0215), (0.0200, 0.0450, 0.0215), (0.0390, 0.0470, 0.0155)],
        [(-0.0450, 0.0640, 0.0150), (-0.0220, 0.0640, 0.0230), (0.0220, 0.0640, 0.0230), (0.0430, 0.0620, 0.0150)],
        [(-0.0410, 0.0735, 0.0120), (-0.0200, 0.0755, 0.0180), (0.0200, 0.0755, 0.0180), (0.0390, 0.0715, 0.0120)]]),
        0.0042, "armor", 0.0012, 20, inside=H(0, 0.05, -0.03), hollow=True)
    # Guards on both sides of the wrist.
    for k in (-1, 1):
        plate(p, G([[(k * x, y, d) for x, y, d in r] for r in (
            [(0.0125, -0.0020, 0.0185), (0.0215, -0.0050, 0.0100), (0.0232, -0.0060, -0.0040), (0.0180, -0.0020, -0.0140)],
            [(0.0150, 0.0090, 0.0175), (0.0245, 0.0080, 0.0105), (0.0262, 0.0080, -0.0040), (0.0200, 0.0100, -0.0150)],
            [(0.0170, 0.0170, 0.0165), (0.0285, 0.0160, 0.0080), (0.0290, 0.0160, -0.0050), (0.0225, 0.0190, -0.0150)])]),
            0.0026, "armor", 0.0009, 20, inside=H(0, 0.006, 0), hollow=True)
    # Thumb root.
    hull(p, [H(*q) for q in ((-0.0230, 0.010, 0.003), (-0.0230, 0.010, -0.011), (-0.0400, 0.023, -0.009), (-0.0410, 0.026, 0.002), (-0.0350, 0.036, 0.004), (-0.0330, 0.036, -0.010))], "mech", 0.001, 22, bright=False)
    plate(p, G([[(-0.0215, 0.0120, 0.0095), (-0.0300, 0.0120, 0.0040), (-0.0300, 0.0120, -0.0060)],
                [(-0.0320, 0.0220, 0.0095), (-0.0445, 0.0215, 0.0035), (-0.0435, 0.0210, -0.0070)],
                [(-0.0370, 0.0310, 0.0070), (-0.0455, 0.0280, 0.0025), (-0.0445, 0.0270, -0.0050)]]), 0.0026, "armor", 0.0009, 20, inside=H(-0.02, 0.024, -0.004), hollow=True)


def octo(y, w, a, b):
    return [H(x * w, y, d * (a if d > 0 else b)) for x, d in ((0.5, 0.92), (0.95, 0.4), (0.95, -0.4), (0.5, -0.92), (-0.5, -0.92), (-0.95, -0.4), (-0.95, 0.4), (-0.5, 0.92))]


def cuff(p, s):
    """Dark core, a steel socket for the wrist ball and two pistons in the open."""
    loft(p, [octo(-0.280, 0.036 * s, 0.040 * s, 0.032 * s), octo(-0.215, 0.041 * s, 0.043 * s, 0.036 * s), octo(-0.110, 0.034 * s, 0.035 * s, 0.031 * s), octo(-0.040, 0.0215, 0.0205, 0.0205)], "mech", 0)
    ring = lambda y, r: [H(r * math.sin(math.tau * j / 14), y, r * math.cos(math.tau * j / 14)) for j in range(14)]
    loft(p, [ring(-0.052, 0.0200), ring(-0.044, 0.0228), ring(-0.034, 0.0228), ring(-0.031, 0.0212)], "mech", 0)
    # Socket: a faceted collar, its upper half an armour scale that rises over the wrist.
    r = lambda y, lift, w, b: [H(b * w * math.sin(math.tau * j / 10), y + lift * max(0.0, math.cos(math.tau * j / 10)), b * w * math.cos(math.tau * j / 10)) for j in range(10)]
    loft(p, [r(-0.0300, 0.000, 0.0225, 1.0), r(-0.0270, 0.000, 0.0245, 1.0), r(-0.0175, 0.0045, 0.0240, 1.0), r(-0.0150, 0.0060, 0.0215, 1.0), r(-0.0190, 0.0060, 0.0195, 1.0)], "plate2", 0.0009, 40, "edge",
         kinds=["plate2", "plate2", "plate2", "inner", "inner"])


def side_glow(p, x0, x1, y0, y1, d, s):
    """A bar of constant width in the seam between the upper and the lower shells."""
    for k in (-1, 1):
        loft(p, [[H(k * (x + a) * s, y, d + b) for a, b in ((0, 0.0021), (0.003, 0.0), (0, -0.0021), (-0.006, 0.0))] for x, y in ((x0, y0), (x1, y1))], "glow", 0)


def forearm_heavy(p):
    """Jetpack body: broad stepped scales, a split shell with a sunk spine, an accent blade at the wrist."""
    s = 0.90
    q = lambda rows: G([[(x * s, y, d * s) for x, y, d in r] for r in rows])
    cuff(p, s)
    for k in (-1, 1):
        m = plate(p, q([[(k * x, y, d) for x, y, d in r] for r in (
            [(0.0060, -0.250, 0.0530), (0.0270, -0.250, 0.0475), (0.0500, -0.250, 0.0230), (0.0530, -0.250, 0.0030)],
            [(0.0060, -0.165, 0.0545), (0.0270, -0.165, 0.0480), (0.0495, -0.165, 0.0230), (0.0525, -0.165, 0.0030)],
            [(0.0060, -0.095, 0.0465), (0.0240, -0.095, 0.0405), (0.0425, -0.095, 0.0195), (0.0450, -0.095, 0.0030)],
            [(0.0055, -0.036, 0.0360), (0.0185, -0.042, 0.0315), (0.0320, -0.050, 0.0155), (0.0345, -0.056, 0.0040)])]),
            0.0055, "armor", 0.0014, inside=H(0, -0.13, 0), hollow=False)
        # Glow bar on the shoulder facet, with a step toward the wrist.
        n = (k * 0.73, 0, -0.68)
        bar(m, [H(k * 0.0405 * s, -0.186, 0.033 * s), H(k * 0.0405 * s, -0.140, 0.033 * s), H(k * 0.0345 * s, -0.122, 0.034 * s), H(k * 0.0325 * s, -0.082, 0.029 * s)], n, 0.0044, 0.0032, 0.0011, slant=0.6)
        groove(m, [H(k * 0.0140 * s, -0.160, 0.05), H(k * 0.0140 * s, -0.128, 0.05), H(k * 0.0200 * s, -0.118, 0.05), H(k * 0.0190 * s, -0.060, 0.05)], (k * 0.28, 0, -0.96), 0.0011, 0.0011, step=0.012)
        groove(m, [H(k * 0.0475 * s, -0.200, 0.013), H(k * 0.0475 * s, -0.150, 0.013), H(k * 0.0440 * s, -0.138, 0.013), H(k * 0.0415 * s, -0.092, 0.012)], (k * 0.99, 0, -0.14), 0.0011, 0.0011, step=0.012)
    # Sunk spine between the halves, with cross slots.
    sp = plate(p, q([[(-0.0070, -0.250, 0.0470), (0, -0.250, 0.0490), (0.0070, -0.250, 0.0470)], [(-0.0070, -0.165, 0.0485), (0, -0.165, 0.0505), (0.0070, -0.165, 0.0485)],
                     [(-0.0070, -0.060, 0.0350), (0, -0.060, 0.0370), (0.0070, -0.060, 0.0350)]]), 0.004, "plate2", 0, inside=H(0, -0.13, 0), hollow=True, bright=False)
    # Rear scale over the main shell.
    r = plate(p, q([
        [(-0.0560, -0.300, 0.0100), (-0.0530, -0.300, 0.0260), (-0.0300, -0.300, 0.0535), (0, -0.300, 0.0610), (0.0300, -0.300, 0.0535), (0.0530, -0.300, 0.0260), (0.0560, -0.300, 0.0100)],
        [(-0.0570, -0.250, 0.0070), (-0.0545, -0.250, 0.0255), (-0.0300, -0.250, 0.0530), (0, -0.250, 0.0605), (0.0300, -0.250, 0.0530), (0.0545, -0.250, 0.0255), (0.0570, -0.250, 0.0070)],
        [(-0.0565, -0.226, 0.0070), (-0.0540, -0.218, 0.0250), (-0.0300, -0.202, 0.0525), (0, -0.182, 0.0590), (0.0300, -0.202, 0.0525), (0.0540, -0.218, 0.0250), (0.0565, -0.226, 0.0070)]]),
        0.0055, "armor", 0.0014, inside=H(0, -0.25, 0), hollow=False)
    # Accent blade with a keel, on a dark bed.
    plate(p, q([[(0, -0.1420, 0.0540)] * 3, [(-0.0170, -0.1180, 0.0480), (0, -0.1180, 0.0560), (0.0170, -0.1180, 0.0480)],
                [(-0.0155, -0.0660, 0.0415), (0, -0.0660, 0.0480), (0.0155, -0.0660, 0.0415)], [(-0.0075, -0.0270, 0.0340), (0, -0.0170, 0.0360), (0.0075, -0.0270, 0.0340)]]),
          0.0050, "accent", 0.0013, inside=H(0, -0.08, 0), hollow=True)
    under(p, s)
    side_glow(p, 0.0490, 0.0415, -0.190, -0.090, -0.0010, s)


def under(p, s):
    q = lambda rows: G([[(x * s, y, d * s) for x, y, d in r] for r in rows])
    low = plate(p, q([
        [(0.053, -0.290, -0.004), (0.040, -0.290, -0.032), (0.018, -0.290, -0.044), (-0.018, -0.290, -0.044), (-0.040, -0.290, -0.032), (-0.053, -0.290, -0.004)],
        [(0.052, -0.180, -0.004), (0.038, -0.180, -0.032), (0.017, -0.180, -0.044), (-0.017, -0.180, -0.044), (-0.038, -0.180, -0.032), (-0.052, -0.180, -0.004)],
        [(0.045, -0.105, -0.004), (0.032, -0.105, -0.027), (0.015, -0.105, -0.037), (-0.015, -0.105, -0.037), (-0.032, -0.105, -0.027), (-0.045, -0.105, -0.004)],
        [(0.035, -0.060, -0.004), (0.026, -0.052, -0.020), (0.012, -0.044, -0.027), (-0.012, -0.044, -0.027), (-0.026, -0.052, -0.020), (-0.035, -0.060, -0.004)]]),
        0.0050, "plate2", 0.0013, inside=H(0, -0.13, 0), hollow=False)
    for k in (-1, 1):
        groove(low, [H(k * 0.0440 * s, -0.200, -0.02), H(k * 0.0440 * s, -0.140, -0.02), H(k * 0.0360 * s, -0.120, -0.02), H(k * 0.0340 * s, -0.080, -0.017)], (k * 0.9, 0, 0.43), 0.0011, 0.0010, step=0.012)


def forearm_climber(p):
    """Climber: a slim, pointed shell with an open window onto the winch rods, accents on the flanks."""
    s = 0.80
    q = lambda rows: G([[(x * s, y, d * s) for x, y, d in r] for r in rows])
    cuff(p, s)
    full = lambda half: [(-x, y, d) for x, y, d in reversed(half)] + half
    m = plate(p, q([
        full([(0.0140, -0.300, 0.0590), (0.0320, -0.300, 0.0500), (0.0510, -0.300, 0.0250), (0.0540, -0.300, 0.0030)]),
        full([(0.0140, -0.190, 0.0590), (0.0310, -0.190, 0.0500), (0.0500, -0.190, 0.0240), (0.0530, -0.190, 0.0030)]),
        full([(0.0130, -0.100, 0.0490), (0.0260, -0.100, 0.0420), (0.0430, -0.100, 0.0205), (0.0455, -0.100, 0.0030)]),
        full([(0.0085, -0.022, 0.0375), (0.0180, -0.032, 0.0325), (0.0320, -0.048, 0.0160), (0.0350, -0.058, 0.0040)])]),
        0.0060, "armor", 0.0013, inside=H(0, -0.13, 0), hollow=False)
    # Window with two rods.
    slot(m, [H(-0.0075, -0.196, 0.05), H(-0.0075, -0.092, 0.045), H(-0.0035, -0.080, 0.045), H(0.0075, -0.080, 0.045), H(0.0075, -0.184, 0.05), H(0.0035, -0.196, 0.05)], (0, 0.05, -1), 0.0042, 0.0012, floor="mech")
    lift = lambda y: 0.0590 * s + (0.0490 - 0.0590) * s * (y + 0.190) / 0.090 if y > -0.190 else 0.0590 * s
    for x in (-0.0036, 0.0036):
        lathe(p, H(x, -0.190, lift(-0.19) - 0.0024), H(x, -0.086, lift(-0.086) - 0.0024), [(0, 0.0022), (0.034, 0.0022), (0.036, 0.0031), (0.070, 0.0031), (0.072, 0.0022), (0.104, 0.0022)], 8, "steel", w=0)
    for k in (-1, 1):
        n = (k * 0.46, 0, -0.89)
        bar(m, [H(k * 0.0225 * s, -0.170, 0.05), H(k * 0.0225 * s, -0.128, 0.045), H(k * 0.0195 * s, -0.112, 0.04), H(k * 0.0165 * s, -0.060, 0.035)], n, 0.0036, 0.0030, 0.0010, slant=0.6)
        # Accent blade along the flank.
        c = lambda x, y, d: (k * (x + 0.0032), y, d + 0.0030)
        plate(p, q([[c(0.0430, -0.232, 0.0340)] * 2, [c(0.0345, -0.196, 0.0455), c(0.0480, -0.206, 0.0270)], [c(0.0300, -0.112, 0.0385), c(0.0420, -0.118, 0.0225)], [c(0.0290, -0.074, 0.0270)] * 2]),
              0.0050, "accent", 0.0011, inside=H(0, -0.14, 0), hollow=True)
        groove(m, [H(k * 0.0470 * s, -0.225, 0.011), H(k * 0.0470 * s, -0.150, 0.011), H(k * 0.0400 * s, -0.130, 0.011), H(k * 0.0380 * s, -0.070, 0.0095)], (k * 0.99, 0, -0.14), 0.0010, 0.0010, step=0.012)
        # Fairlead fins beside the wrist.
        hull(p, [H(k * x, y, d) for x, y, d in ((0.0215, -0.060, 0.0100), (0.0300, -0.060, 0.0080), (0.0215, -0.060, -0.0060), (0.0290, -0.060, -0.0050), (0.0245, -0.014, 0.0060), (0.0275, -0.014, 0.0050),
                                              (0.0245, -0.018, -0.0040), (0.0275, -0.018, -0.0035))], "armor", 0.0009, 22)
    # Crest behind the window.
    plate(p, q([[(-0.0120, -0.300, 0.0610), (0, -0.300, 0.0690), (0.0120, -0.300, 0.0610)], [(-0.0120, -0.250, 0.0605), (0, -0.250, 0.0680), (0.0120, -0.250, 0.0605)], [(0, -0.206, 0.0600)] * 3]),
          0.0050, "armor", 0.0012, inside=H(0, -0.25, 0), hollow=True)
    under(p, s)
    side_glow(p, 0.0490, 0.0425, -0.200, -0.095, -0.0010, s)


def upper(p, heavy):
    """Upper arm, from the elbow at the origin toward the shoulder at -Y: a joint drum, a thick shell and a cap."""
    s = 1.0 if heavy else 0.90
    q = lambda rows: G([[(x * s, y, d * s) for x, y, d in r] for r in rows])
    lathe(p, H(-0.050 * s, 0, 0), H(1, 0, 0), [(0, 0.028 * s), (0.008, 0.040 * s), (0.092 * s, 0.040 * s), (0.100 * s, 0.028 * s)], 12, "mech", w=0)
    for k in (-1, 1):
        lathe(p, H(k * 0.048 * s, 0, 0), H(k, 0, 0), [(0, 0.020 * s), (0.007, 0.017 * s)], 8, "steel", w=0)
    loft(p, [octo(-0.320, 0.056 * s, 0.058 * s, 0.050 * s), octo(-0.200, 0.058 * s, 0.060 * s, 0.052 * s), octo(-0.090, 0.050 * s, 0.050 * s, 0.044 * s), octo(-0.020, 0.030 * s, 0.032 * s, 0.030 * s)], "mech", 0)
    for k in (-1, 1):
        m = plate(p, q([[(k * x, y, d) for x, y, d in r] for r in (
            [(0.0060, -0.300, 0.0800), (0.0460, -0.300, 0.0660), (0.0750, -0.300, 0.0240), (0.0720, -0.300, -0.0300)],
            [(0.0060, -0.190, 0.0840), (0.0480, -0.190, 0.0690), (0.0780, -0.190, 0.0250), (0.0750, -0.190, -0.0300)],
            [(0.0060, -0.075, 0.0600), (0.0340, -0.082, 0.0500), (0.0560, -0.090, 0.0180), (0.0540, -0.096, -0.0220)])]),
            0.0075, "armor", 0.0018, inside=H(0, -0.18, 0), hollow=False)
        bar(m, [H(k * 0.062 * s, -0.250, 0.046 * s), H(k * 0.062 * s, -0.175, 0.047 * s), H(k * 0.055 * s, -0.150, 0.045 * s), H(k * 0.048 * s, -0.110, 0.038 * s)],
            (k * 0.73, 0, -0.68), 0.0055, 0.0040, 0.0013, slant=0.6)
    # Elbow cap with an accent wedge.
    plate(p, q([[(0, -0.090, 0.0700)] * 3, [(-0.0300, -0.045, 0.0520), (0, -0.045, 0.0640), (0.0300, -0.045, 0.0520)], [(-0.0240, 0.010, 0.0420), (0, 0.014, 0.0500), (0.0240, 0.010, 0.0420)],
                [(-0.0100, 0.036, 0.0180), (0, 0.042, 0.0220), (0.0100, 0.036, 0.0180)]]), 0.0060, "accent", 0.0016, inside=H(0, -0.03, 0), hollow=True)
    plate(p, q([[(-0.0640, -0.250, -0.0340), (-0.0300, -0.250, -0.0640), (0.0300, -0.250, -0.0640), (0.0640, -0.250, -0.0340)],
                [(-0.0500, -0.100, -0.0300), (-0.0240, -0.100, -0.0520), (0.0240, -0.100, -0.0520), (0.0500, -0.100, -0.0300)]]), 0.0060, "plate2", 0.0015, inside=H(0, -0.17, 0), hollow=False)


def bulk(objects, fn):
    """Reshapes built pieces. Blender space: x across the hand, -y out of its back, z toward the fingertips."""
    for o in objects:
        o.data.transform(o.matrix_basis)
        o.matrix_basis.identity()
        for v in o.data.vertices:
            fn(v.co)


def armoured(width, back, front):
    """Thicker: wider, much deeper on the armoured back, barely on the side that touches the weapon."""
    def fn(co):
        co.x *= width
        co.y *= back if co.y < 0 else front
    return fn


def swell(objects, stops):
    """Widens a limb across its axis: (y, factor) stops from the elbow end to the wrist end."""
    def factor(y):
        for (a, fa), (b, fb) in zip(stops, stops[1:]):
            if y <= b:
                return fa + (fb - fa) * min(max((y - a) / (b - a), 0.0), 1.0)
        return stops[-1][1]
    def widen(co):
        f = factor(co.z)
        co.x *= f
        co.y *= f
    bulk(objects, widen)


# Forearms: heaviest behind the wrist guard, and a solid wrist.
FOREARM_GIRTH = [(-0.180, 1.45), (-0.060, 1.28), (-0.020, 1.18)]


def make(heavy):
    """Source objects named like the game's hands: RPalm, RForearm, RIndex1 ... and their mirror images."""
    out = {}
    jobs = [("Palm", lambda p: palm(p, heavy)), ("Forearm", forearm_heavy if heavy else forearm_climber), ("Upper", lambda p: upper(p, heavy))]
    jobs += [(f"{FINGERS[i]}{k + 1}", lambda p, i=i, k=k: segment(p, i, k)) for i in range(5) for k in range(3)]
    for name, job in jobs:
        p = Part("R" + name, None, (0, 0, 0))
        job(p)
        for o in p.objects:
            kit.drop_inner(o)
        if name == "Forearm":
            swell(p.objects, FOREARM_GIRTH)
        elif name == "Palm":
            bulk(p.objects, armoured(1.12, 1.35, 1.0))
        elif name != "Upper":
            bulk(p.objects, armoured(1.18, 1.35, 0.96))
        out["R" + name] = p.objects
        out["L" + name] = [mirrored(o) for o in p.objects]
    return out
