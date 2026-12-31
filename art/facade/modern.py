"""Between-the-wars factory, 9 m: long window strips between concrete bands, brick aprons, a tall stair window at one end."""
from parts import *

H = 9.0
APRON = -0.03
FLOORS = [(1.04, 2.52), (4.06, 5.54), (7.02, 8.20)] # sill and head of each strip
ORDER = {"front": "cornerwest", "side": "cornerfront", "rear": "cornerside", "west": "cornerrear"}


def strip(k, f, u0, u1, z0, z1, seed, fields):
	"""One long opening: steel windows between slim concrete mullions; some fields were closed later."""
	z0, z1 = course(z0), course(z1)
	hole = (u0, u1, z0, z1)
	returns(k, f, u0, u1, z0, z1, APRON, DEEP, CAST)
	k.interior(f, u0, u1, z0, z1, DEEP)
	OPENINGS.append((f.name, u0, u1, z0, z1))
	n = len(fields)
	w = (u1 - u0) / n
	for i, kind in enumerate(fields):
		a, b = u0 + i * w + (0.07 if i else 0.0), u0 + (i + 1) * w - (0.07 if i < n - 1 else 0.0)
		s = f"{seed}{i}"
		if i: k.block(f, a - 0.14, a, -0.32, -0.075, z0, z1, CAST, density=0.6, bevel=0.0)
		if kind == "w":
			cols = max(3, int(round((b - a) / 0.42)))
			k.window(f, a, b, z0 + 0.01, z1, -0.20, cols, 4, s, vent=(0, 1, cols - 1, 3) if rnd(s, "v") < 0.45 else None, tilt=-0.4 * rnd(s, "t"), broken=0.08 + 0.18 * rnd(s, "b"), gone=0.03 + 0.12 * rnd(s, "g"))
		elif kind == "b":
			k.tint = 1.1
			k.wall(f, a, b, z0, z1, -0.13, COMMON)
			k.tint = 1.0
		elif kind == "t": boards(k, f, a, b, z0, z1, -0.14, s, lost=(1, 5))
		elif kind == "l": louvre(k, f, a, b, z0, z1, -0.16)
	k.extrude(f, [(-0.30, z0 - 0.02), (-0.03, z0 - 0.09), (0.055, z0 - 0.09), (0.07, z0 - 0.078), (0.07, z0 - 0.03), (0.055, z0 - 0.018), (-0.30, z0 + 0.012)], np.linspace(u0 - 0.06, u1 + 0.06, 9), CAST, wobble=0.006, key="sill" + seed)
	k.extrude(f, [(APRON - 0.02, z1), (0.05, z1), (0.065, z1 + 0.012), (0.065, z1 + 0.20), (0.05, z1 + 0.215), (APRON - 0.02, z1 + 0.24)], np.linspace(u0 - 0.06, u1 + 0.06, 9), CAST, wobble=0.006, key="head" + seed)
	for i in range(n + 1):
		u = u0 + i * w
		stain(f, u - 0.07, u + 0.07, z0 - 0.09, 0.4 + 0.9 * rnd(seed, i, "st"), 0.35 + 0.3 * rnd(seed, i, "ss"))
	stain(f, u0, u1, z0 - 0.09, 0.4, 0.5)
	stain(f, u0, u1, z1, 0.5, 0.5)
	return hole


def crown(k, f):
	k.extrude(f, [(-0.05, 8.66), (0.06, 8.66), (0.075, 8.675), (0.075, 8.98), (0.06, 9.0), (-0.05, 9.03)], np.linspace(-0.07, 8.07, 10), CAST, wobble=0.007, key="crown" + f.name)
	stain(f, 0.0, 8.0, 8.66, 0.5, 0.6)


def build(tessellate):
	k = start(H, 7, soot={n: (8.66, 0.35, 0.5) for n in FACES}, wet=[("front", 0.2, 0.3, 0.5), ("side", 7.6, 0.3, 0.7), ("rear", 5.0, 0.4, 0.8), ("west", 0.4, 0.3, 0.7)],
		coats=[dict(face="front", seed=7100, cracks=((7.0, 7.9, -1.5, 2.2), (6.15, 3.4, -1.7, 1.8))), dict(face="rear", seed=7300, tide=1.1, cracks=((2.0, 3.6, -1.2, 2.2), (6.6, 3.0, -2.0, 1.6)))])
	f = FACES["front"]
	k.tag = "front"
	L = (0.42, 5.52)
	holes = [strip(k, f, *L, *FLOORS[i], f"mf{i}", kinds) for i, kinds in enumerate(("wbw", "www", "wtw"))]
	door = (6.22, 7.32, 0.0, course(2.28))
	stair = (6.32, 7.22, course(3.30), course(8.05))
	holes.append(opening(k, f, *door, APRON, COMMON, inner=False))
	steel_door(k, f, *door, -0.26)
	holes.append(opening(k, f, *stair, APRON, COMMON))
	k.window(f, *stair, -0.16, 2, 12, "stair", broken=0.18, gone=0.08)
	k.wall(f, 0.0, 8.0, 0.0, H, APRON, COMMON, holes=holes, left=ORDER["front"], right="cornerfront")
	cut = [(door[0], door[1], 0.0, door[3]), stair]
	k.coat(f, 5.72, 7.985, 0.0, 8.68, APRON, 0.030, 711, tessellate, level=0.12, holes=cut, flush="rt", hurt=[(7.7, 1.0, 0.5, 1.4), (5.9, 4.4, 0.4, 1.3), (7.7, 6.2, 0.35, 0.9)])
	for a, b, lo, hi in ((6.20, 6.32, stair[2], stair[3]), (7.22, 7.34, stair[2], stair[3]), (6.20, 7.34, stair[3], stair[3] + 0.13)): # plain frame of the stair window
		k.block(f, a, b, -0.05, 0.045, lo, hi, CAST, density=0.6)
	sill(k, f, 6.28, 7.26, -0.18, 0.08, stair[2])
	k.block(f, 5.95, 7.6, -0.05, 0.145, 2.44, 2.60, CAST, density=0.7, bevel=0.012) # door canopy, cut back to the wall
	stain(f, 5.95, 7.6, 2.44, 0.9, 0.8)
	pipe(k, f, 5.64, 0.2, 8.60)
	crown(k, f)

	k.coarse = True
	f = FACES["side"]
	k.tag = "side"
	holes = [strip(k, f, 0.42, 7.40, *FLOORS[i], f"ms{i}", kinds) for i, kinds in enumerate(("blww", "wwbw", "wwww"))]
	k.wall(f, 0.0, 8.0, 0.0, H, APRON, COMMON, holes=holes, left=ORDER["side"], right="cornerside")
	pipe(k, f, 7.68, 0.9, 8.60)
	crown(k, f)
	spall(k, f, 3.0, FLOORS[1][1] + 0.12, 0.7, 0.17, 0.066, "ms", upright=False)

	f = FACES["west"]
	k.tag = "west"
	holes = [strip(k, f, 0.75, 7.58, *FLOORS[i], f"mw{i}", kinds) for i, kinds in enumerate(("wwtb", "wbww", "wwlw"))]
	k.wall(f, 0.0, 8.0, 0.0, H, APRON, COMMON, holes=holes, left=ORDER["west"], right="cornerwest")
	pipe(k, f, 0.38, 0.25, 8.60, hopper=True)
	crown(k, f)
	spall(k, f, 5.4, FLOORS[0][1] + 0.12, 0.5, 0.15, 0.066, "mw", upright=False)

	f = FACES["rear"]
	k.tag = "rear"
	gate = (1.0, 3.0, 0.0, course(2.62))
	holes = [opening(k, f, *gate, APRON, COMMON, inner=False)]
	k.shutter(f, gate[0] + 0.05, gate[1] - 0.05, 0.02, gate[3], -0.2, "mg")
	for u, s in ((gate[0], 1), (gate[1], -1)):
		k.block(f, min(u, u + s * 0.08), max(u, u + s * 0.08), -0.28, -0.14, 0.0, gate[3], METAL, v0=0.27, density=0.5)
	head(k, f, gate[0], gate[1], gate[3], APRON, layer=CONCRETE)
	for i, (u, z, kind) in enumerate(((1.0, 4.2, "w"), (3.7, 4.2, "b"), (6.2, 4.2, "w"), (1.0, 7.1, "w"), (3.7, 7.1, "w"), (6.2, 7.1, "t"), (6.2, 1.3, "w"))):
		z0, z1 = course(z), course(z + 1.05)
		if kind == "b":
			holes.append(blocked(k, f, u, u + 1.15, z0, z1, APRON, f"mr{i}"))
			head(k, f, u, u + 1.15, z1, APRON)
			sill(k, f, u, u + 1.15, -0.1, 0.045, z0)
		else:
			holes.append(lintel_window(k, f, u, u + 1.15, z0, z1, APRON, 3, 3, f"mr{i}", broken=0.2, gone=0.1))
			if kind == "t": boards(k, f, u, u + 1.15, z0, z1, -0.07, f"mrb{i}", lost=(3,))
	k.wall(f, 0.0, 8.0, 0.0, H, APRON, COMMON, holes=holes, left=ORDER["rear"], right="cornerrear")
	k.coat(f, 3.35, 5.95, 0.0, 3.5, APRON, 0.028, 733, tessellate, level=0.16, hurt=[(5.0, 0.7, 0.7, 1.3), (3.5, 2.8, 0.5, 0.8)])
	k.tube([f.at(5.02, 0.0, 3.55), f.at(5.02, 0.045, 3.72), f.at(5.02, 0.045, 9.5)], 0.085, 9, RUST, 0.3)
	for z in (4.5, 6.4, 8.2):
		k.block(f, 4.90, 5.14, APRON, 0.05, z, z + 0.05, RUST, density=0.3)
		stain(f, 4.92, 5.12, z, 0.9, 0.8, "rust")
	ladder(k, f, 7.65, 2.5, 9.45, H, d=APRON, w=0.40)
	cable(k, f, [(0.3, 3.4), (5.6, 3.36), (5.6, 1.9)])
	fuse_box(k, f, 5.6, 1.45, APRON + 0.028)
	crown(k, f)
	k.coarse = False
	corner(k, H, COMMON, APRON)
	roof_deck(k, H, 81, patches=5, fillet=0.06)
	for name, f in FACES.items(): # cast upstand
		k.tag = name
		k.extrude(f, [(-0.05, 9.02), (0.02, 9.02), (0.02, 9.10), (0.008, 9.112), (-0.24, 9.10), (-0.25, 9.0)], np.linspace(-0.02, 8.02, 7), CAST, wobble=0.01, key="up" + name)
	ground(k, [("front", 0.0, 6.2), ("front", 7.35, 8.0), ("side", 0.0, 8.0), ("rear", 0.0, 0.95), ("rear", 3.05, 8.0), ("west", 0.0, 8.0)],
		[("front", 5.64, 0.4, 0.7, "wet"), ("front", 7.7, 0.4, 0.8, "render"), ("front", 2.8, 0.9, 0.5, "brick"), ("side", 7.68, 0.5, 1.1, "wet"), ("side", 3.0, 0.8, 0.7, "render"), ("side", 0.9, 0.6, 0.5, "brick"),
			("rear", 5.0, 0.7, 1.1, "render"), ("rear", 7.2, 0.6, 0.5, "wet"), ("west", 0.38, 0.5, 0.9, "wet"), ("west", 5.4, 0.8, 0.6, "render"), ("west", 6.9, 0.5, 0.5, "brick")], 81, slabs=5)
	return k
