"""Weapon parts in rifle author space: x right, y up, f forward, in metres."""
from math import cos, sin, tau

from mathutils import Matrix

import kit
from kit import Part, bar, blade, hull, lathe, loft, slot, tube
from rifle import beam, grip, mark, rod, slab


def sleeve(part, y, profile, count, finishes):
    """Annular profile. Repeat the first ring to close the shell without filling the bore."""
    rings = [[(r * sin((i + .5) * tau / count), y + r * cos((i + .5) * tau / count), f)
              for i in range(count)] for f, r in profile]
    return loft(part, rings + rings[:1], caps=False, w=0, kinds=finishes)


def brow(part, f, y, x, w, h, length):
    hull(part, [(x + s * w, y + high, f + z + (high / h) * .004)
                for s in (-1, 1) for high in (0, h) for z in (-length, length)], "plate2", .0007, 25, "crease")


def octagon(part, f0, f1, y, r0, r1, kind, w=0, bright=False):
    """An angular collar or block round the bore: flat top, bottom and sides."""
    rings = [[(r * sin((i + .5) * tau / 8), y + r * cos((i + .5) * tau / 8), f) for i in range(8)]
             for f, r in ((f0, r0), (f1, r1))]
    return loft(part, rings, kind, w, 25, bright)


def flutes(part, f0, f1, y, ridge, floor, count, kind):
    """A barrel with cut flutes: two ridge points and one sunk point per flute."""
    ring = []
    for i in range(count):
        for turn, r in ((-.17, ridge), (.17, ridge), (.5, floor)):
            theta = (i + turn) * tau / count
            ring.append((r * sin(theta), r * cos(theta)))
    return loft(part, [[(x, y + h, f) for x, h in ring] for f in (f0, f1)], kind, 0, 25)


def sniper(parts, detail):
    """An anti-materiel rifle: slab receiver, shrouded fluted barrel, square brake, deep magazine."""
    body, mag, bolt, scope = (parts[k] for k in ("Body", "Magazine", "Bolt", "Scope"))
    edge = .0014 if detail else 0
    sides = 10 if detail else 6
    # Receiver: one deep slab, flat topped under the rail.
    beam(body, [(-.182, [(.022, .050), (.033, .038), (.032, -.022), (.022, -.036)]),
                (-.140, [(.026, .057), (.039, .041), (.038, -.030), (.024, -.046)]),
                (.150, [(.026, .057), (.039, .041), (.038, -.030), (.024, -.048)]),
                (.182, [(.022, .052), (.033, .040), (.033, -.022), (.020, -.040)])], "plate2", edge, True)
    first = len(body.objects)
    # Fore-end: the underside stays where the support hand closes on it, the bulk sits above.
    beam(body, [(.176, [(.022, .048), (.034, .034), (.030, -.010), (.019, -.028)]),
                (.350, [(.022, .048), (.034, .034), (.030, -.010), (.019, -.028)]),
                (.372, [(.026, .056), (.043, .036), (.040, -.022), (.022, -.044)]),
                (.486, [(.026, .054), (.042, .034), (.038, -.020), (.022, -.040)]),
                (.520, [(.018, .040), (.028, .028), (.027, -.008), (.017, -.020)])], "armor", edge, "crease")
    mark(body, 2, first)
    if detail:
        grip(body)
    else:
        slab(body, [(-.080, -.036), (-.102, -.132), (-.122, -.146), (-.159, -.136), (-.125, -.041)], -.015, .015)
    rod(body, [(-.085, -.040), (-.081, -.074), (-.018, -.070), (-.002, -.042)], .018, .005, "steel", edge)
    rod(body, [(-.048, -.037), (-.050, -.054), (-.042, -.064)], .009, .005, "steel", edge)
    # Magazine well collar.
    slab(body, [(-.004, -.040), (.134, -.040), (.128, -.062), (.004, -.062)], -.030, .030, "armor", edge, "crease")

    first = len(body.objects)
    # Skeleton stock: deep comb beam, heavy lower strut, a tall butt plate and a raised cheek plate.
    rod(body, [(-.170, .022), (-.250, .014), (-.322, .010)], .040, .034, "armor", edge, True)
    rod(body, [(-.160, -.026), (-.232, -.064), (-.320, -.086)], .032, .024, "steel", edge)
    if detail:
        rod(body, [(-.236, .004), (-.250, -.068)], .020, .018, "mech", edge)
    slab(body, [(-.318, .046), (-.346, .038), (-.350, -.092), (-.330, -.118), (-.300, -.100), (-.306, .030)],
         -.029, .029, "plate2", edge, "crease")
    if detail:
        slab(body, [(-.346, .034), (-.360, .028), (-.362, -.086), (-.348, -.092)], -.025, .025, "mech", edge, "crease")
    slab(body, [(-.308, .030), (-.288, .062), (-.196, .064), (-.170, .042)], -.026, .026, "plate2", edge, True)

    mark(body, 1, first)

    # Heavy fluted barrel out of the shroud, banded twice.
    first = len(body.objects)
    flutes(body, .505, .842, .013, .0235, .0165, 8 if detail else 4, "steel")
    octagon(body, .508, .548, .013, .032, .029, "mech", edge * .6)
    if detail:
        octagon(body, .682, .706, .013, .029, .029, "armor", edge * .6, "crease")
    octagon(body, .812, .838, .013, .027, .032, "mech", edge * .6)
    # Muzzle brake: two open ports between a rear block, a middle web and a front plate.
    for f0, f1, wide, low, high in ((.836, .861, .040, -.015, .041), (.886, .906, .044, -.016, .042),
                                    (.932, .952, .046, -.017, .043)):
        slab(body, [(f0 - .010, low), (f1 - .010, low), (f1, .013), (f1 - .010, high), (f0 - .010, high), (f0, .013)],
             -wide, wide, "plate2", edge, "crease")
    for low, high in ((-.014, -.002), (.028, .040)):
        slab(body, [(.838, low), (.936, low), (.936, high), (.838, high)], -.016, .016, "armor", 0, "crease")
    slab(body, [(.950, .003), (.953, .003), (.953, .023), (.950, .023)], -.010, .010, "inner", 0)

    mark(body, 3, first)

    seamed = None
    for side in (-1, 1):
        # Bolted flank plate over the receiver, with a red seam.
        flank = slab(body, [(-.160, .030), (-.130, .044), (.092, .044), (.122, .032), (.168, .028),
                            (.150, .006), (-.108, .002), (-.150, .010)], side * .036, side * .044, "armor", edge, "crease")
        # Lower armour in two heavy steps.
        for f0, f1 in ((-.112, -.024), (-.012, .140)) if detail else ((-.112, .140),):
            slab(body, [(f0, -.004), (f1, -.004), (f1 + .010, -.014), (f1 - .004, -.032), (f0 + .008, -.032), (f0 - .006, -.018)],
                 side * .036, side * .042, "plate2", edge * .7, "crease")
        # Shroud cheek above the hand, running into the deep front jaw.
        first = len(body.objects)
        outline = [(.180, .016), (.206, .040), (.452, .040), (.500, .024), (.514, -.004),
                   (.470, -.022), (.386, -.022), (.352, .002), (.200, .002)]
        if side < 0 or not detail:
            cheek = slab(body, outline, side * .032, side * .046, "plate2", edge, "crease")
        if detail:
            bar(flank, [(side * .044, .017, -.132), (side * .044, .017, -.052), (side * .044, .030, -.026),
                        (side * .044, .030, .070), (side * .044, .018, .104)], (side, 0, 0), .0046, .0015, .0009)
            if side < 0:
                bar(cheek, [(-.046, .012, .212), (-.046, .012, .300), (-.046, .026, .326),
                            (-.046, .026, .430), (-.046, .014, .462)], (-1, 0, 0), .0046, .0015, .0009)
                seamed = cheek
            else:
                # The same cheek mirrored: cut on this side, the boolean drops the seam.
                body.objects.append(kit.mirrored(seamed))
            mark(body, 2, first)
            first = len(body.objects)
            # Slanted vent ribs on the jaw and bolt heads on the flank.
            for i in range(3):
                f = .392 + i * .028
                slab(body, [(f, .004), (f + .012, .004), (f - .002, -.018), (f - .014, -.018)],
                     side * .044, side * .050, "steel", .0006, "crease")
            mark(body, 2, first)
            for f in (-.134, .128):
                lathe(body, (side * .040, -.019, f), (side * 1, -.019, f), [(0, .0062), (.0066, .0045)],
                      6, "steel", w=0)
        else:
            mark(body, 2, first)
            slab(body, [(-.128, .015), (-.050, .015), (-.024, .028), (.070, .028), (.070, .031), (-.025, .031),
                        (-.051, .018), (-.128, .018)], side * .0441, side * .0447, "glow", 0)
            slab(body, [(.214, .010), (.300, .010), (.326, .024), (.430, .024), (.430, .028), (.325, .028),
                        (.299, .014), (.214, .014)], side * .0461, side * .0467, "glow", 0)

    # Solid rail: a deep bar with coarse teeth.
    slab(body, [(-.150, .054), (.196, .054), (.208, .046), (.208, .040), (-.150, .040)], -.019, .019,
         "mech", edge, "crease")
    if detail:
        for i in range(6):
            f = -.142 + i * .062
            slab(body, [(f, .053), (f + .036, .053), (f + .031, .064), (f + .004, .064)], -.019, .019,
                 "steel", .0007, "crease")
    else:
        slab(body, [(-.142, .053), (.190, .053), (.186, .064), (-.138, .064)], -.019, .019, "steel", 0)
    # Chunky mounts: a clamp on the rail and a split ring round the tube.
    first = len(body.objects)
    for f in (-.050, .108):
        slab(body, [(f - .026, .060), (f + .026, .060), (f + .017, .086), (f - .017, .086)], -.027, .027,
             "plate2", edge, "crease")
        octagon(scope, f - .017, f + .017, .105, .037, .037, "armor", edge * .6, "crease")
    mark(body, 4, first)

    # Bipod plates hung under the front jaw, one each side; they swing down as the rifle is drawn.
    for side, piece in ((-1, 7), (1, 8)) if detail else ():
        first = len(body.objects)
        hull(body, [(side * (x + s * .005), y, .480 + d) for s in (-1, 1) for x, y, d in
                    ((.030, -.022, -.022), (.030, -.022, .026), (.052, -.066, -.004), (.052, -.066, .040))],
             "plate2", edge, 20, True)
        hull(body, [(side * (x + s * .008), y, f) for s in (-1, 1) for x, y in ((.050, -.062), (.056, -.074))
                    for f in (.462, .512)], "armor", edge, 20, True)
        mark(body, piece, first)

    sleeve(scope, .105, [(-.146, .030), (-.134, .035), (-.082, .035), (-.062, .028), (.140, .028),
                         (.178, .047), (.262, .048), (.276, .042), (.276, .037), (.196, .034),
                         (.150, .021), (-.056, .020), (-.088, .027), (-.146, .027)],
           14 if detail else 8, ["edge", "armor", "steel", "plate2", "plate2", "armor", "steel", "edge",
                                  "inner", "inner", "inner", "inner", "inner", "inner"])
    # Angular hood round the objective and two turrets on a square saddle.
    if detail:
        octagon(scope, .012, .070, .105, .036, .036, "plate2", edge * .6, "crease")
    lathe(scope, (0, .134, .041), (0, 1, .041), [(0, .019), (.016, .019), (.021, .015), (.025, .015)],
          sides, "steel", w=edge * .4, bright="crease")
    if detail:
        lathe(scope, (.028, .105, .041), (1, .105, .041), [(0, .016), (.015, .016), (.020, .012)],
              sides, "steel", w=edge * .4, bright="crease")
    for side in (-1, 1) if detail else ():
        slab(scope, [(.186, .139), (.268, .139), (.284, .128), (.196, .128)], side * .012, side * .034,
             "armor", edge * .6, "crease")

    mark(scope, 4, 0)
    # Deep box magazine.
    slab(mag, [(.006, -.044), (.122, -.044), (.138, -.138), (.126, -.156), (.026, -.160), (.012, -.146)],
         -.023, .023, "mech", edge, "crease")
    if detail:
        slab(mag, [(.022, -.152), (.132, -.148), (.134, -.164), (.026, -.170)], -.027, .027, "armor", edge, "crease")
    for side in (-1, 1):
        cheek = slab(mag, [(.024, -.068), (.110, -.066), (.126, -.130), (.116, -.142), (.030, -.144)],
                     side * .022, side * .027, "plate2", edge, "crease")
        if detail:
            bar(cheek, [(side * .027, -.128, .040), (side * .027, -.128, .080), (side * .027, -.108, .100)],
                (side, 0, 0), .0038, .0012, .0008)
        else:
            slab(mag, [(.040, -.128), (.080, -.128), (.100, -.108), (.100, -.104), (.078, -.124), (.040, -.124)],
                 side * .0271, side * .0277, "glow", 0)

    mark(mag, 5, 0)
    # Bolt: thick body, a crank that clears the flank plate, and a big faceted knob.
    lathe(bolt, (0, .013, -.121), (0, .013, 1), [(0, .013), (.190, .013), (.200, .010)], sides, "steel", w=edge * .5)
    tube(bolt, (.010, .015, -.067), (.072, -.020, -.067), .0085, .0105, n=8, w=edge)
    hull(bolt, [(x, y, f) for x, y in ((.059, -.020), (.079, -.037), (.097, -.022), (.085, .004), (.068, -.001))
                for f in (-.090, -.046)], "armor", edge, 20, True)
    mark(bolt, 6, 0)


def pistol(parts, detail):
    body, slide, mag = (parts[k] for k in ("Body", "Slide", "Magazine"))
    edge = .0013 if detail else 0
    beam(body, [(-.154, [(.009, .006), (.015, -.010), (.017, -.032), (.011, -.047)]),
                (-.110, [(.014, .011), (.020, .003), (.020, -.034), (.013, -.048)]),
                (.091, [(.014, .011), (.020, .003), (.019, -.029), (.014, -.034)]),
                (.158, [(.012, .010), (.019, .002), (.015, -.023), (.010, -.026)])], "mech", edge, "crease")
    ring = [(-.144, .015, .032, .050, .015), (-.118, .023, .037, .056, .015), (.080, .023, .038, .054, .016),
            (.134, .025, .037, .048, .014), (.167, .017, .027, .041, .013)]
    beam(slide, [(f, [(w*.66, h), (w, corner), (w, base), (.011, base-.004)]) for f, w, corner, h, base in ring],
         "armor", edge, True)
    mark(slide, 1, 0)
    first = len(body.objects)
    sleeve(body, .030, [(.071, .008), (.148, .010), (.182, .009), (.182, .004), (.160, .004)],
           10 if detail else 8, ["steel", "steel", "edge", "inner", "inner"])
    mark(body, 2, first)
    # The real grip and angled mag well leave a continuous silhouette with the upper slide.
    beam(body, [(-.156, [(.009, -.034), (.014, -.054), (.014, -.134), (.011, -.153)]),
                (-.107, [(.013, -.026), (.017, -.039), (.017, -.122), (.011, -.148)]),
                (-.073, [(.010, -.028), (.017, -.041), (.010, -.071), (.008, -.081)])], "mech", edge, "crease")
    rod(body, [(-.081, -.044), (-.065, -.074), (.010, -.073), (.032, -.032)], .017, .006, "plate2", edge, "crease")
    rod(body, [(-.039, -.035), (-.043, -.050), (-.034, -.061)], .008, .005, "steel", edge)
    slab(mag, [(-.148, -.079), (-.107, -.075), (-.120, -.145), (-.104, -.148), (-.111, -.160), (-.163, -.169),
               (-.172, -.157)], -.013, .013, "plate2", edge, True)
    mark(mag, 5, 0)
    for side in (-1, 1):
        first = len(slide.objects)
        flank = slab(slide, [(-.119, .026), (-.090, .041), (.082, .041), (.130, .029), (.134, .020), (-.105, .020)],
                     side * .022, side * .025, "plate2", edge, "crease")
        if detail:
            bar(flank, [(side * .025, .028, -.062), (side * .025, .028, -.004), (side * .025, .035, .016),
                        (side * .025, .035, .078)], (side, 0, 0), .0032, .0012, .0006)
            for f in (-.109, -.095, -.081, .092, .106):
                slab(slide, [(f, .036), (f+.0045, .039), (f+.014, .022), (f+.010, .020)],
                     side * .025, side * .027, "steel", .00055, "crease")
            for f in (.055, .073, .091):
                slab(body, [(f, -.019), (f+.010, -.019), (f+.012, -.024), (f, -.024)],
                     side * .019, side * .022, "steel", .0005)
        else:
            slab(slide, [(-.065, .027), (.008, .027), (.022, .033), (.083, .033), (.083, .036), (.021, .036),
                         (.007, .030), (-.065, .030)], side * .0251, side * .0255, "glow", 0)
        slab(body, [(-.146, -.057), (-.119, -.061), (-.102, -.077), (-.122, -.129), (-.145, -.134),
                    (-.153, -.115)], side * .014, side * .019, "steel", edge, "crease")
        slab(body, [(-.031, -.009), (-.005, .002), (.119, .002), (.148, -.006), (.139, -.017),
                    (.032, -.023), (-.016, -.019)], side * .018, side * .022, "plate2", edge, "crease")
        mark(slide, 3 if side < 0 else 4, first)
        first = len(slide.objects)
        brow(slide, -.106, .052, side * .010, .004, .007, .008)
        mark(slide, 6, first)
    first = len(slide.objects)
    brow(slide, .123, .046, 0, .004, .011, .008)
    slab(slide, [( .116, .056), (.120, .060), (.126, .060), (.126, .056)], -.002, .002, "glow", 0)
    mark(slide, 6, first)


def knife(parts, detail):
    """A powered split blade: two plated rails round a lit core, in three segments that run out of the guard, and a
    knuckle bow that locks round the fist. Authored at its final size. The edge is below, the tip at f .273.
    Draw pieces: 0 grip, 1 to 3 blade segments from the root, 4 knuckle bow, 5 pommel."""
    body = parts["Body"]
    edge = .0011 if detail else 0

    # Grip: an eight-sided core with raised plates between the fingers, and the emitter block the blade runs out of.
    beam(body, [(-.104, [(.009, .014), (.017, .007), (.017, -.008), (.009, -.015)]),
                (.000, [(.009, .015), (.018, .008), (.018, -.009), (.009, -.016)])], "mech", edge, "crease")
    if detail:
        for f in (-.090, -.066, -.042, -.018):
            beam(body, [(f, [(.011, .017), (.019, .009), (.019, -.010), (.011, -.018)]),
                        (f + .009, [(.011, .017), (.019, .009), (.019, -.010), (.011, -.018)])], "plate2", .0007, "crease")
    block = slab(body, [(-.002, .040), (.014, .050), (.026, .046), (.026, -.050), (.012, -.056), (-.004, -.030), (-.008, .012)],
                 -.022, .022, "armor", edge, True)
    for side in (-1, 1):
        if detail:
            slot(block, [(side * .022, .028, .003), (side * .022, .028, .019), (side * .022, -.030, .019), (side * .022, -.022, .010)],
                 (side, 0, 0), .0025, .0010, floor="glow", wall="crease")
        else:
            slab(body, [(.008, .026), (.018, .026), (.018, -.028), (.008, -.020)], side * .0221, side * .0228, "glow", 0)

    # Blade segments: spine rail, core, edge rail.
    seg = (
        # f0, f1, upper outline, lower outline
        (.022, .106, [(.022, .012), (.022, .036), (.040, .045), (.106, .043), (.106, .010)],
                     [(.022, -.012), (.106, -.012), (.106, -.047), (.046, -.049), (.022, -.036)]),
        (.104, .192, [(.104, .009), (.104, .038), (.176, .035), (.192, .029), (.192, .008)],
                     [(.104, -.012), (.192, -.011), (.192, -.043), (.176, -.046), (.104, -.043)]),
        (.190, .273, [(.190, .008), (.190, .030), (.222, .029), (.262, .008), (.240, .006)],
                     [(.190, -.010), (.236, -.008), (.273, -.002), (.234, -.038), (.190, -.042)]),
    )
    for i, (f0, f1, high, low) in enumerate(seg):
        first = len(body.objects)
        half = .0105 - i * .0015
        rail = slab(body, high, -half, half, "plate2", edge * .8, "crease")
        blade(body, [(0, y, f) for f, y in low], (1, 0, 0), half * 1.9, .42, "steel" if not detail else "plate2", edge * .34, True,
              spine=((0, -.016, f0), (0, -.016, f1)))
        # The core: a lit bar held clear of both rails.
        slab(body, [(f0, -.0050), (f1 - (.026 if i == 2 else 0), -.0046), (f1 - (.012 if i == 2 else 0), .0002),
                    (f1 - (.026 if i == 2 else 0), .0046), (f0, .0050)], -.0034, .0034, "glow", 0)
        # Clamp that bridges the rails at the root of the segment.
        for side in (-1, 1):
            slab(body, [(f0 + .004, .016), (f0 + .016, .016), (f0 + .012, -.018), (f0, -.018)],
                 side * .0045, side * (half + .0022), "armor", edge * .5, "crease")
        # Spine plate, stepped down toward the tip.
        if i < 2:
            top = .043 if i == 0 else .037
            slab(body, [(f0 + .012, top - .004), (f0 + .020, top + .007), (f1 - .022, top + .005), (f1 - .008, top - .006)],
                 -half - .002, half + .002, "armor", edge * .7, "crease")
        if detail:
            for side in (-1, 1):
                x = side * half
                if i < 2:
                    y = .025 if i == 0 else .021
                    bar(rail, [(x, y - .002, f0 + .022), (x, y - .002, f0 + .044), (x, y + .006, f0 + .054), (x, y + .006, f1 - .012)],
                        (side, 0, 0), .0042, .0012, .0007)
                else:
                    bar(rail, [(x, .017, f0 + .016), (x, .016, f0 + .040)], (side, 0, 0), .0040, .0012, .0007)
        mark(body, i + 1, first)

    # Knuckle bow: a heavy strap from the block round the front of the fingers, hooking back under the pommel.
    first = len(body.objects)
    path = [(.010, -.048), (.004, -.071), (-.040, -.076), (-.092, -.072), (-.116, -.050), (-.114, -.030)]
    rod(body, path, .030, .009, "armor", edge * .8, True)
    for f in (-.026, -.052, -.078) if detail else ():
        slab(body, [(f - .010, -.077), (f + .010, -.078), (f + .006, -.087), (f - .007, -.087)], -.011, .011, "plate2", edge * .5, "crease")
    for side in (-1, 1):
        slab(body, [(-.014, -.0745), (-.086, -.0715), (-.086, -.0745), (-.014, -.0775)], side * .0150, side * .0157, "glow", 0)
    for o in body.objects[first:]:
        o.data.transform(Matrix.Translation((-.012, 0, 0)))
    mark(body, 4, first)

    # Pommel: a wedge cap the thumb rests on.
    first = len(body.objects)
    slab(body, [(-.104, .019), (-.116, .022), (-.126, .010), (-.124, -.016), (-.106, -.021), (-.102, -.012)],
         -.020, .020, "steel", edge, "crease")
    if detail:
        for side in (-1, 1):
            slab(body, [(-.110, .010), (-.118, .008), (-.117, -.008), (-.110, -.010)], side * .020, side * .023, "plate2", .0006, "crease")
    mark(body, 5, first)


def low_rifle(parts, _detail):
    body, mag = parts["Body"], parts["Magazine"]
    beam(body, [(-.180, [(.014, .026), (.020, .018), (.020, -.025), (.014, -.039)]),
                (-.140, [(.014, .042), (.024, .028), (.023, -.031), (.014, -.042)]),
                (.118, [(.014, .039), (.024, .027), (.022, -.041), (.014, -.067)]),
                (.188, [(.014, .041), (.026, .028), (.022, -.022), (.012, -.041)]),
                (.444, [(.013, .038), (.024, .026), (.023, -.015), (.011, -.025)])], "armor", 0)
    lathe(body, (0, .012, .435), (0, .012, 1), [(0, .012), (.139, .010), (.150, .015), (.226, .014), (.240, .012)],
          8, "steel", w=0)
    slab(body, [(-.302, .026), (-.254, .031), (-.163, .017), (-.161, -.034), (-.246, -.044), (-.298, -.080)],
         -.018, .018, "plate2", 0)
    slab(body, [(-.120, -.037), (-.079, -.037), (-.108, -.143), (-.158, -.148), (-.149, -.106)], -.016, .016, "mech", 0)
    rod(body, [(-.082, -.040), (-.080, -.073), (-.016, -.073), (-.003, -.058)], .012, .005, "steel", 0)
    for x in (-.017, .017):
        slab(body, [(.022, .053), (.084, .053), (.079, .104), (.045, .112), (.021, .103)], x-.004, x+.004, "steel", 0)
    slab(body, [(.015, .039), (.088, .039), (.083, .057), (.020, .057)], -.022, .022, "steel", 0)
    slab(body, [(.022, .099), (.080, .099), (.078, .113), (.023, .113)], -.017, .017, "plate2", 0)
    slab(mag, [(.016, -.033), (.085, -.028), (.114, -.175), (.108, -.198), (.035, -.214), (.026, -.190)],
         -.015, .015, "plate2", 0)
    # Toothed rail, a sight base that joins the housing to it, and a faceted stock strut.
    for i in range(13):
        f = .100 + i * .025
        slab(body, [(f, .036), (f+.017, .036), (f+.013, .049), (f+.004, .049)], -.010, .010, "steel", 0)
    slab(body, [(.006, .034), (.098, .034), (.088, .056), (.018, .056)], -.019, .019, "steel", 0)
    rod(body, [(-.166, .006), (-.230, .002), (-.296, -.058)], .040, .012, "steel", 0)
    for s in (-1, 1):
        slab(body, [(-.144, .001), (-.103, .026), (.065, .026), (.096, .010), (.071, -.013), (-.086, -.014)],
             s * .024, s * .027, "plate2", 0)
        slab(body, [(.169, .018), (.209, .034), (.394, .034), (.435, .023), (.417, .016), (.201, .014)],
             s * .023, s * .027, "steel", 0)
        slab(body, [(.165, .008), (.204, .016), (.405, .016), (.435, .009), (.404, .013), (.202, .013), (.166, .005)],
             s * .0271, s * .028, "glow", 0)
        # Slanted vents and receiver facets catch the light along the flat flank.
        for i in range(4):
            f = .222 + i * .047
            slab(body, [(f, .010), (f+.014, .010), (f+.030, -.010), (f+.016, -.010)], s * .022, s * .0265, "steel", 0)
        slab(body, [(-.070, -.018), (.060, -.018), (.084, -.030), (.052, -.043), (-.052, -.035)], s * .019, s * .0255, "steel", 0)
        slab(body, [(-.092, .030), (.004, .030), (.012, .036), (-.084, .037)], s * .014, s * .022, "edge", 0)


# Girth added after modelling, so grips, muzzle, scope and every point along the length stay where they were.
# Blender space: x across, y forward, z up.
def sniper_body(co):
    if co.y > .522:
        # Barrel and brake, round the bore.
        g = 1.75 if co.y < .824 else 1.55
        co.x *= g
        co.z = .013 + (co.z - .013) * g
        return
    if -.17 < co.y < .004 and co.z < -.034:
        return # trigger grip and guard
    stock = co.y <= -.17
    support = .172 < co.y < .368 and co.z < .0 # where the left hand closes
    co.x *= 1.10 if support else 1.55
    if co.z > .030:
        co.z += .007
    elif stock and co.z < -.05:
        co.z = -.05 + (co.z + .05) * 1.12
    elif -.14 < co.y < .17 and co.z < -.020:
        co.z -= .010
    elif co.y > .368 and co.z < -.010:
        co.z = -.010 + (co.z + .010) * 1.30


def sniper_magazine(co):
    co.x *= 1.55
    co.y = .070 + (co.y - .070) * 1.08
    if co.z < -.060:
        co.z = -.060 + (co.z + .060) * 1.12


def sniper_bolt(co):
    co.x *= 1.40


HEFT = {"sniper": {"Body": sniper_body, "Magazine": sniper_magazine, "Bolt": sniper_bolt}}


def build(name, detail):
    maker, pieces = {
        "sniper": (sniper, ("Body", "Magazine", "Bolt", "Scope")),
        "pistol": (pistol, ("Body", "Slide", "Magazine")),
        "knife": (knife, ("Body",)),
        "rifle": (low_rifle, ("Body", "Magazine")),
    }[name]
    parts = {key: Part(key, None, (0, 0, 0)) for key in pieces}
    maker(parts, detail)
    if name in HEFT:
        for key, shape in HEFT[name].items():
            for o in parts[key].objects:
                o.data.transform(o.matrix_basis)
                o.matrix_basis.identity()
                for v in o.data.vertices:
                    shape(v.co)
    return {key: part.objects for key, part in parts.items()}
