"""Daylight factory, 6 m: a cast concrete frame, wide steel windows, low brick panels. The rear is a blind party wall."""
from parts import *

H = 6.0
BACK = -0.17
COLS = [(0.42, 2.62), (2.98, 5.02), (5.38, 7.58)]
ROWS = [(0.0, 2.52), (3.14, 5.40)]


def cell(k, f, u0, u1, z0, z1, kind, seed):
	"""What fills one field of the frame."""
	spandrel = course(z0 + 0.92)
	if kind == "window":
		k.wall(f, u0, u1, z0, spandrel, BACK, COMMON)
		k.sheet(f, [[(u0, BACK, spandrel), (u1, BACK, spandrel)], [(u0, DEEP, spandrel), (u1, DEEP, spandrel)]], CONCRETE, 0.4, out=UP)
		cols = max(5, int(round((u1 - u0) / 0.31)))
		rows = max(4, int(round((z1 - spandrel) / 0.36)))
		q = int(rnd(seed, "vent") * (cols - 3)) + 1
		k.window(f, u0 + 0.01, u1 - 0.01, spandrel + 0.01, z1, BACK - 0.03, cols, rows, seed, vent=(q, 1, q + 2, rows - 1) if rnd(seed, "v") < 0.7 else None,
			tilt=-0.42 * rnd(seed, "tilt"), broken=0.10 + 0.14 * rnd(seed, "b"), gone=0.04 + 0.12 * rnd(seed, "g"))
		k.interior(f, u0, u1, spandrel, z1, DEEP)
		sill(k, f, u0 + 0.07, u1 - 0.07, BACK - 0.03, BACK + 0.07, spandrel)
		OPENINGS.append((f.name, u0, u1, spandrel, z1))
	elif kind == "brick": # window closed in later, two bricks and a poor joint tell when
		mid = course(z0 + 0.92)
		k.wall(f, u0, u1, z0, mid, BACK, COMMON)
		k.tint = 1.12
		k.wall(f, u0, u1, mid, z1, BACK + 0.025, BRICK)
		k.tint = 1.0
		k.sheet(f, [[(u0, BACK, mid), (u1, BACK, mid)], [(u0, BACK + 0.025, mid), (u1, BACK + 0.025, mid)]], BRICK, 0.4, out=-UP)
		OPENINGS.append((f.name, u0, u1, z0, z1))
	elif kind == "gate":
		k.shutter(f, u0 + 0.05, u1 - 0.05, 0.03, z1, BACK - 0.05, seed)
		for u, s in ((u0, 1), (u1, -1)):
			k.block(f, min(u, u + s * 0.08), max(u, u + s * 0.08), BACK - 0.13, BACK + 0.01, 0.0, z1, METAL, v0=0.27, density=0.5)
		OPENINGS.append((f.name, u0, u1, z0, z1))
	elif kind == "door": # small door in a boarded field
		mid = u0 + 1.02
		k.wall(f, mid, u1, z0, z1, BACK, COMMON)
		k.wall(f, u0, mid, course(2.24), z1, BACK, COMMON)
		k.sheet(f, [[(mid, BACK, z0), (mid, BACK, course(2.24))], [(mid, BACK - 0.16, z0), (mid, BACK - 0.16, course(2.24))]], COMMON, 0.4, out=-f.r)
		steel_door(k, f, u0, mid, 0.0, course(2.24), BACK - 0.13)
		vent(k, f, mid + 0.45, mid + 0.85, course(1.7), course(2.0), BACK + 0.02)
		OPENINGS.append((f.name, u0, mid, z0, course(2.24)))


def frame(k, name, kinds):
	f = FACES[name]
	k.tag = name
	k.wall(f, 0.0, 8.0, 0.0, H, 0.0, CAST, holes=[(a, b, c, d) for a, b in COLS for c, d in ROWS])
	for c, (u0, u1) in enumerate(COLS):
		for r, (z0, z1) in enumerate(ROWS):
			returns(k, f, u0, u1, z0, z1, 0.0, DEEP if kinds[r][c] == "window" else BACK - 0.2, sides="lrt" if r == 0 else "lrbt")
			cell(k, f, u0, u1, z0, z1, kinds[r][c], f"{name}{r}{c}")
		stain(f, u0, u0 + 0.14, 3.14, 0.9, 0.9)
		stain(f, u1 - 0.14, u1, 3.14, 0.8, 0.8)
	# Slab edges cast proud of the frame.
	band(k, f, -0.02, 8.02, 2.78, 0.16, 0.055, CAST, 0.3)
	k.extrude(f, [(-0.05, 5.74), (0.085, 5.74), (0.10, 5.752), (0.10, 5.90), (0.085, 5.915), (-0.05, 5.94)], np.linspace(-0.09, 8.09, 9), CAST, wobble=0.006, key="eave" + name)
	stain(f, 0.0, 8.0, 5.74, 0.5, 0.6)


def rear(k, tessellate):
	"""Party wall: the frame shows, filled with cheap brick; a taller neighbour's plaster still sticks to it."""
	f = FACES["rear"]
	k.tag = "rear"
	fields = [(0.42, 3.80, 0.0, 2.78), (4.20, 7.58, 0.0, 2.78), (0.42, 3.80, 3.14, 5.68), (4.20, 7.58, 3.14, 5.68)]
	k.wall(f, 0.0, 8.0, 0.0, H, 0.0, CAST, holes=fields)
	door = (5.1, 6.5, 0.0, course(2.3))
	small = (1.3, 2.2, course(4.3), course(5.0))
	for i, (u0, u1, z0, z1) in enumerate(fields):
		returns(k, f, u0, u1, z0, z1, 0.0, -0.06, sides="lrt" if z0 == 0 else "lrbt")
		holes = []
		if i == 1:
			holes = [opening(k, f, *door, -0.05, COMMON, inner=False)]
			timber_doors(k, f, *door, -0.22, "fr")
			head(k, f, door[0], door[1], door[3], -0.05)
		if i == 2:
			holes = [opening(k, f, *small, -0.05, COMMON)]
			k.window(f, *small, -0.17, 3, 2, "fr2", gone=0.2)
			head(k, f, small[0], small[1], small[3], -0.05, lap=0.12)
		k.tint = (1.0, 0.94, 1.08, 1.0)[i]
		k.wall(f, u0, u1, z0, z1, -0.05, COMMON, holes=holes)
		k.tint = 1.0
	k.coat(f, 0.42, 3.80, 0.0, 2.78, -0.05, 0.028, 313, tessellate, level=0.10, flush="lt", hurt=[(3.2, 0.9, 0.7, 1.5), (1.2, 0.4, 0.5, 0.8)])
	pipe(k, f, 4.0, 0.2, 5.6, hopper=True)
	k.extrude(f, [(-0.05, 5.74), (0.085, 5.74), (0.10, 5.752), (0.10, 5.90), (0.085, 5.915), (-0.05, 5.94)], np.linspace(-0.09, 8.09, 9), CAST, wobble=0.006, key="eaverear")
	stain(f, 0.0, 8.0, 5.74, 0.5, 0.6)
	k.tube([f.at(7.78, 0.05, 0.6), f.at(7.78, 0.05, 5.6)], 0.045, 7, METAL, 0.27)


def build(tessellate):
	k = start(H, 2, soot={n: (5.74, 0.3, 0.45) for n in FACES}, wet=[("rear", 4.0, 0.3, 0.7), ("side", 0.2, 0.3, 0.6), ("west", 7.8, 0.3, 0.4)],
		coats=[dict(face="rear", seed=2900, cracks=((1.0, 2.6, -1.5, 1.6), (2.6, 2.7, -1.2, 1.2)))])
	frame(k, "front", [["window", "gate", "window"], ["window", "window", "brick"]])
	frame(k, "side", [["brick", "window", "window"], ["window", "window", "window"]])
	frame(k, "west", [["window", "window", "door"], ["window", "brick", "window"]])
	rear(k, tessellate)
	for name, u, z, w, h in (("front", 2.80, 1.35, 0.24, 0.62), ("front", 7.79, 4.3, 0.26, 0.5), ("side", 0.21, 2.0, 0.26, 0.9), ("side", 5.20, 4.6, 0.22, 0.45), ("west", 2.80, 3.6, 0.22, 0.6), ("rear", 7.79, 1.1, 0.22, 0.5)):
		k.tag = name
		spall(k, FACES[name], u, z, w, h, 0.0, f"{name}{u}")
	f = FACES["side"]
	k.tag = "side"
	pipe(k, f, 2.80, 0.2, 5.62)
	SHELL["wet"].append(("side", 2.80, 0.25, 0.5))
	f = FACES["west"]
	k.tag = "west"
	ladder(k, f, 5.0 - 0.02, 2.5, 6.35, H, d=0.0, w=0.40)
	cable(k, FACES["front"], [(0.2, 2.62), (7.9, 2.60)], sag=0.03)
	roof_deck(k, H, 31, patches=4, fillet=0.06)
	for name in FACES: # flat upstand cast with the slab
		f = FACES[name]
		k.tag = name
		k.extrude(f, [(-0.05, 5.94), (0.02, 5.94), (0.02, 6.10), (0.008, 6.112), (-0.24, 6.10), (-0.25, 6.0)], np.linspace(-0.02, 8.02, 7), CAST, wobble=0.01, key="up" + name)
	ground(k, [("front", 0.0, 2.95), ("front", 5.05, 8.0), ("side", 0.0, 8.0), ("rear", 0.0, 5.05), ("rear", 6.55, 8.0), ("west", 0.0, 5.36), ("west", 6.42, 8.0)],
		[("front", 0.3, 0.5, 0.5, "render"), ("front", 6.6, 0.6, 0.5, "brick"), ("side", 0.2, 0.5, 1.0, "wet"), ("side", 2.8, 0.4, 0.8, "wet"), ("side", 6.5, 0.8, 0.4, "render"),
			("rear", 4.0, 0.4, 0.9, "wet"), ("rear", 3.0, 0.7, 0.9, "render"), ("west", 7.8, 0.4, 0.6, "wet"), ("west", 1.5, 0.8, 0.5, "brick")], 31, slabs=4)
	return k
