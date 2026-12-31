"""Spinning mill, 12 m: tall brick piers through four floors, narrow arched windows, a corbel table, taking-in doors on the side."""
from parts import *

H = 12.0
BAY = -0.115
TOP = course(11.02) # head of the recessed bays
SILLS = [1.25, 4.05, 6.85, 9.45]
TALL = [1.50, 1.65, 1.65, 1.35]
ORDER = {"front": "cornerwest", "side": "cornerfront", "rear": "cornerside", "west": "cornerrear"}


def light(k, f, u0, u1, floor, kind, seed, d=BAY, layer=BRICK):
	z0, z1 = course(SILLS[floor]), course(SILLS[floor] + TALL[floor])
	h = opening(k, f, u0, u1, z0, z1, d, layer, rise=0.12, inner=kind == "w")
	if kind == "w":
		k.window(f, u0, u1, z0, z1, d - 0.12, 3, 5 if TALL[floor] > 1.4 else 4, seed, vent=(0, 3, 3, 4) if rnd(seed, "v") < 0.4 else None, tilt=-0.3 * rnd(seed, "t") - 0.1, broken=0.08 + 0.2 * rnd(seed, "b"), gone=0.03 + 0.12 * rnd(seed, "g"))
	elif kind == "b":
		k.tint = 1.1
		k.wall(f, u0, u1, z0, z1, d - 0.07, COMMON)
		k.tint = 1.0
	elif kind == "t":
		boards(k, f, u0, u1, z0, z1, d - 0.08, seed, lost=(2, 5))
		k.sheet(f, [[(u0, d - 0.2, z0), (u1, d - 0.2, z0)], [(u0, d - 0.2, z1), (u1, d - 0.2, z1)]], INTERIOR, density=0.3)
	sill(k, f, u0, u1, d - 0.14, d + 0.07, z0)
	return h


def crown(k, f):
	"""Corbel table over the bays and a brick cornice."""
	z = TOP
	for i in range(3):
		d = 0.0 + (i + 1) * 0.022
		k.sheet(f, [[(-d, 0.0, z + (4 + i) * CH), (8 + d, 0.0, z + (4 + i) * CH)], [(-d, d, z + (4 + i) * CH), (8 + d, d, z + (4 + i) * CH)], [(-d, d, z + (5 + i) * CH), (8 + d, d, z + (5 + i) * CH)]], BRICK, out=f.n - UP)
	c = z + 7 * CH
	k.extrude(f, [(-0.03, c), (0.08, c), (0.095, c + 0.03), (0.135, c + 0.05), (0.143, c + 0.07), (0.143, c + 0.13), (0.125, c + 0.145), (-0.05, c + 0.18)], np.linspace(-0.13, 8.13, 20), CONCRETE, v0=0.335, wobble=0.012, key="mill" + f.name)
	stain(f, 0.0, 8.0, c, 0.9, 0.7)


def bays(k, name, fields, layer=BRICK, gates=()):
	"""fields: (u0, u1, [(window u0, u1, kinds bottom to top)])."""
	f = FACES[name]
	k.tag = name
	edges = [0.0] + [u for b in fields for u in b[:2]] + [8.0]
	last = len(edges) - 2
	for i in range(0, len(edges), 2):
		a, b = edges[i], edges[i + 1]
		k.wall(f, a, b, 0.0, TOP, 0.0, layer, left=ORDER[name] if i == 0 else f"{name}p{a}", right="corner" + name if i == last else f"{name}p{b}")
	k.wall(f, 0.0, 8.0, TOP + 3 * CH, H + 0.02, 0.0, layer, left=ORDER[name], right="corner" + name)
	for a, b in zip(edges[0::2], edges[1::2]):
		k.wall(f, a, b, TOP, TOP + 3 * CH, 0.0, layer)
	for a, b, lights in fields:
		k.jamb(f, a, 0.0, TOP, 0.0, BAY, layer, 1, f"{name}p{a}")
		k.jamb(f, b, 0.0, TOP, 0.0, BAY, layer, -1, f"{name}p{b}")
		holes = [light(k, f, u0, u1, i, kind, f"{name}{u0}{i}", layer=layer) for u0, u1, kinds in lights for i, kind in enumerate(kinds) if kind in "wbt"]
		for g0, g1, z0, z1, kind in gates:
			if a <= g0 and g1 <= b:
				holes.append(opening(k, f, g0, g1, z0, course(z1), BAY, layer, rise=0.16 if kind == "timber" else 0.0, inner=False))
				if kind == "timber": timber_doors(k, f, g0, g1, z0, course(z1), -0.30, f"{name}{z0}", ajar=1 if 5 < z0 < 9 else None)
				else:
					steel_door(k, f, g0, g1, z0, course(z1), -0.30)
					head(k, f, g0, g1, course(z1), BAY)
				if z0 > 1:
					k.block(f, g0 - 0.08, g1 + 0.08, BAY - 0.12, 0.02, z0 - 0.13, z0 + 0.012, RUST, density=0.8, bevel=0.006)
					stain(f, g0, g1, z0 - 0.12, 0.8, 0.8, "rust")
		k.wall(f, a, b, 0.0, TOP, BAY, layer, holes=holes)
		for i in range(3): # stepped head
			d = BAY + (i + 1) * 0.029
			k.sheet(f, [[(a, BAY, TOP + i * CH), (b, BAY, TOP + i * CH)], [(a, d, TOP + i * CH), (b, d, TOP + i * CH)], [(a, d, TOP + (i + 1) * CH), (b, d, TOP + (i + 1) * CH)]], layer, out=f.n - UP)
		for u, s in ((a, 1), (b, -1)):
			k.sheet(f, [[(u, 0.0, TOP), (u, BAY, TOP)], [(u, 0.0, TOP + 3 * CH), (u, BAY, TOP + 3 * CH)]], layer, out=f.r * s, density=0.6)
	at = 0.0
	for a, b in [(g[0], g[1]) for g in gates if g[2] < 0.1] + [(8.0, 8.0)]: # damp course of blue slabs over a stone foot
		for q0, q1 in zip(edges[0::2], edges[1::2]):
			lo, hi = max(q0, at), min(q1, a)
			if hi - lo > 0.05: k.extrude(f, [(-0.03, 0.0), (0.04, 0.0), (0.04, 0.58), (0.03, 0.60), (-0.03, 0.66)], [lo - 0.02, (lo + hi) / 2, hi + 0.02], CAST, wobble=0.01, key=f"foot{name}{lo}")
		at = b
	crown(k, f)
	return f


def build(tessellate):
	k = start(H, 8, soot={n: (TOP + 7 * CH, 0.6, 0.6) for n in FACES}, bays={n: (TOP, -0.03) for n in ("front", "side", "west")}, wet=[("front", 5.42, 0.3, 0.6), ("side", 0.3, 0.3, 0.8), ("rear", 3.0, 0.4, 1.0), ("west", 7.7, 0.3, 0.6)],
		paint=[("front", 0.0, 8.0, 6.02, 6.62, 6.62, 0.9)],
		coats=[dict(face="rear", seed=8300, tide=1.3, patch=(5.4, 6.8, 0.9, 2.2), cracks=((4.6, 4.2, -1.6, 2.6), (7.0, 4.0, -1.2, 1.8)))])
	# Twin lights with a narrow brick pier between them.
	pair = lambda a, b, l, r: [(a + 0.22, (a + b) / 2 - 0.065, l), ((a + b) / 2 + 0.065, b - 0.22, r)]
	f = bays(k, "front", [(0.52, 2.70, pair(0.52, 2.70, "twww", "wwbw")), (3.10, 4.90, [(3.42, 4.58, "-www")]), (5.30, 7.48, pair(5.30, 7.48, "wwww", "bwtw"))], gates=[(3.42, 4.58, 0.0, 2.45, "steel")])
	for u in (0.26, 2.90, 5.10, 7.74):
		for z in (3.62, 9.10): tie_plate(k, f, u, z)
	pipe(k, f, 5.10 + 0.0, 0.7, 3.2)
	k.coarse = True
	f = bays(k, "side", [(0.52, 2.70, pair(0.52, 2.70, "wwww", "bwww")), (3.20, 4.80, []), (5.30, 7.48, pair(5.30, 7.48, "wbww", "twww"))],
		gates=[(3.42, 4.58, 0.0, 2.45, "timber"), (3.42, 4.58, course(4.05), 5.95, "timber"), (3.42, 4.58, course(6.75), 8.65, "timber"), (3.42, 4.58, course(9.35), 10.85, "timber")])
	for u in (2.95, 5.05): tie_plate(k, f, u, 6.4)
	pipe(k, f, 0.24, 0.2, 11.2, hopper=True)
	f = bays(k, "west", [(0.52, 2.70, pair(0.52, 2.70, "wwwb", "wbww")), (3.10, 4.90, [(3.57, 4.43, "bwww")]), (5.30, 7.48, pair(5.30, 7.48, "bwww", "wwwt"))])
	pipe(k, f, 7.76, 1.3, 11.2, hopper=True)
	for u in (2.90, 5.10): tie_plate(k, f, u, 6.4)
	# Rear: cheap flat wall, a stair tower once stood against it.
	f = FACES["rear"]
	k.tag = "rear"
	holes = [light(k, f, u, u + 0.9, i, kind, f"mr{u}{i}", SIDE, COMMON) for u, kinds in ((1.0, "bwww"), (5.35, "-wbw"), (6.75, "-www")) for i, kind in enumerate(kinds) if kind != "-"]
	for i, z in enumerate((3.35, 6.15, 8.85)): # its landings' doors, bricked up
		holes.append(blocked(k, f, 3.25, 4.15, course(z), course(z + 1.95), SIDE, f"mb{i}", BRICK))
		k.block(f, 2.75, 4.65, SIDE - 0.02, SIDE + 0.02, course(z) - 0.14, course(z) - 0.01, CAST, density=0.6) # sawn-off slab
		stain(f, 2.75, 4.65, course(z) - 0.14, 0.9, 0.7)
	k.wall(f, 0.0, 8.0, 0.0, H, SIDE, COMMON, holes=holes, left=ORDER["rear"], right="cornerrear")
	k.coat(f, 4.72, 7.98, 0.0, 3.95, SIDE, 0.028, 833, tessellate, level=0.12, flush="r", hurt=[(5.0, 0.8, 0.5, 1.4), (7.4, 3.2, 0.6, 0.9)])
	SHELL["paint"].append(("rear", 2.70, 4.70, 0.0, 10.9, 10.9, 0.75)) # the tower's distemper
	pipe(k, f, 2.45, 1.1, 11.2, hopper=True)
	ladder(k, f, 0.45, 2.6, 12.5, H, w=0.40)
	crown(k, f)
	k.coarse = False
	corner(k, H, BRICK, 0.0, ("front", "west"))
	corner(k, H, BRICK, 0.0, ("side", "rear"))
	roof_deck(k, H, 91, patches=5)
	for name in FACES:
		coping(k, name, H + 0.02, missing={"front": (), "side": (5,), "rear": (2, 3), "west": (7,)}[name])
	k.tag = "roof"
	for u, v in ((-2.7, 2.8), (2.8, -2.8)):
		k.tube([(u, v, H), (u, v, H + 0.45)], 0.12, 9, METAL, 0.27)
		k.tube([(u, v, H + 0.44), (u, v, H + 0.47), (u, v, H + 0.54)], 0.21, 10, METAL, 0.27)
	ground(k, [("front", 0.0, 3.4), ("front", 4.6, 8.0), ("side", 0.0, 3.4), ("side", 4.6, 8.0), ("rear", 0.0, 8.0), ("west", 0.0, 8.0)],
		[("front", 5.10, 0.4, 0.8, "wet"), ("front", 1.4, 0.8, 0.5, "brick"), ("side", 0.24, 0.5, 1.1, "wet"), ("side", 6.4, 0.8, 0.6, "brick"), ("rear", 2.45, 0.5, 1.2, "wet"), ("rear", 5.0, 0.6, 1.0, "render"), ("rear", 7.3, 0.5, 0.6, "render"),
			("west", 7.7, 0.5, 1.0, "wet"), ("west", 3.6, 0.9, 0.5, "brick")], 91, slabs=5)
	return k
