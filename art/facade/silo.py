"""Grain silo, 12 m: slip-formed bins as shallow barrels between ribs, a low works floor, a headhouse with small windows."""
from parts import *

H = 12.0
FLOOR, TOP = 3.05, 10.35 # where the bins start and end
PIER = 0.46 # corner piers, as wide as the bins are deep
RIBS = [PIER, PIER + 2.36, PIER + 4.72, 8.0 - PIER]
SAG = 0.42


def bins(k, f, seed):
	"""Three barrels per side: a grid bent to an arc that touches the climbing plane at its middle."""
	n = 12
	for i in range(3):
		a, b = RIBS[i] + (0.0 if i == 0 else 0.10), RIBS[i + 1] - (0.0 if i == 2 else 0.10)
		w = b - a
		radius = (w * w / 4 + SAG * SAG) / (2 * SAG)
		prof = []
		for j in range(n + 1):
			x = -w / 2 + w * j / n
			prof.append((a + w * j / n, math.sqrt(radius * radius - x * x) - radius - 0.004))
		zs = np.linspace(FLOOR, TOP, 7)
		rows = [[(u, d, z) for u, d in prof] for z in zs]
		s = np.concatenate([[0], np.cumsum([math.dist(p, q) for p, q in zip(prof, prof[1:])])])
		off = rnd(seed, i)
		k.tint = 0.93 + 0.16 * rnd(seed, i, "t")
		k.patch(f.grid(rows), [[(off + q / 2.71, -z / 2.71 + off * 3) for q in s] for z in zs], CAST, f.n, smooth=True)
		k.tint = 1.0
		for z in (FLOOR + 1.35, FLOOR + 2.72, FLOOR + 4.05, FLOOR + 5.42, FLOOR + 6.6): # climbing-form joints, a lip of grout
			lip = 0.007 + 0.005 * rnd(seed, i, z)
			k.sheet(f, [[(u, d + 0.001, z - 0.012) for u, d in prof], [(u, d + lip, z) for u, d in prof], [(u, d + 0.001, z + 0.02) for u, d in prof]], CAST, 0.6, smooth=False)
		# Steel hoops drawn round the bins after they cracked.
		for z in ((FLOOR + 0.75, FLOOR + 1.9, FLOOR + 3.3) if i != 1 else (FLOOR + 0.75, FLOOR + 1.9)):
			if rnd(seed, i, z, "hoop") < 0.30: continue
			k.sheet(f, [[(u, d + 0.018, z) for u, d in prof], [(u, d + 0.018, z + 0.06) for u, d in prof]], RUST, 0.6)
			k.sheet(f, [[(u, d + 0.018, z + 0.06) for u, d in prof], [(u, d, z + 0.06) for u, d in prof]], RUST, 0.3, out=UP)
			k.block(f, (a + b) / 2 - 0.05, (a + b) / 2 + 0.05, 0.0, 0.055, z - 0.01, z + 0.07, RUST, density=0.4, bevel=0.008)
			stain(f, a + 0.05, b - 0.05, z, 0.9, 0.6, "rust")
		for u, d in (prof[0], prof[-1]):
			OPENINGS.append((f.name, max(0.0, u - 0.42) if u > RIBS[i] + 1 else max(0.0, u - 0.1), min(8.0, u + 0.42) if u < RIBS[i] + 1 else min(8.0, u + 0.1), FLOOR, TOP))
	for i, r in enumerate(RIBS): # flat ribs in the valleys
		a, b = (0.0, PIER) if i == 0 else (8.0 - PIER, 8.0) if i == 3 else (r - 0.12, r + 0.12)
		if i in (0, 3): # the corners are full height piers
			k.sheet(f, [[(a, 0.0, FLOOR), (b, 0.0, FLOOR)], [(a, 0.0, TOP), (b, 0.0, TOP)]], CAST)
			u, s = (b, 1) if i == 0 else (a, -1)
			k.sheet(f, [[(u, 0.0, FLOOR), (u, -SAG - 0.02, FLOOR)], [(u, 0.0, TOP), (u, -SAG - 0.02, TOP)]], CAST, 0.6, out=f.r * s)
		else:
			k.sheet(f, [[(a, -SAG + 0.03, FLOOR), (b, -SAG + 0.03, FLOOR)], [(a, -SAG + 0.03, TOP), (b, -SAG + 0.03, TOP)]], CAST)
	k.sheet(f, [[(PIER, 0.0, FLOOR), (8 - PIER, 0.0, FLOOR)], [(PIER, -SAG - 0.02, FLOOR + 0.05), (8 - PIER, -SAG - 0.02, FLOOR + 0.05)]], CAST, 0.6, out=UP) # ledge
	k.sheet(f, [[(PIER, 0.0, TOP), (8 - PIER, 0.0, TOP)], [(PIER, -SAG - 0.02, TOP), (8 - PIER, -SAG - 0.02, TOP)]], CAST, 0.6, out=-UP)


def works_floor(k, f, fields, seed):
	"""Ground storey: thick piers with hopper gates, doors and louvres between them."""
	holes = []
	for i, (u0, u1, z1, kind) in enumerate(fields):
		z0 = 1.15 if kind in ("window", "louvre") else 0.0
		deep = kind in ("window", "dark")
		returns(k, f, u0, u1, z0, z1, 0.0, DEEP if deep else -0.30, sides="lrt" if z0 == 0 else "lrbt")
		holes.append((u0, u1, z0, z1))
		OPENINGS.append((f.name, u0, u1, z0, z1))
		s = f"{seed}{i}"
		if kind == "window":
			k.window(f, u0, u1, z0, z1, -0.2, max(3, int((u1 - u0) / 0.32)), 4, s, broken=0.2, gone=0.15)
			k.interior(f, u0, u1, z0, z1, DEEP)
			stain(f, u0, u1, z0, 0.6, 0.7)
		elif kind == "louvre":
			louvre(k, f, u0 + 0.02, u1 - 0.02, z0 + 0.02, z1 - 0.02, -0.12, pitch=0.095)
			stain(f, u0, u1, z0, 0.8, 0.8, "rust")
		elif kind == "gate":
			k.shutter(f, u0 + 0.05, u1 - 0.05, 0.03, z1, -0.24, s)
			for u, q in ((u0, 1), (u1, -1)): k.block(f, min(u, u + q * 0.08), max(u, u + q * 0.08), -0.30, -0.18, 0.0, z1, METAL, v0=0.27, density=0.5)
		elif kind == "doors":
			louvre_doors(k, f, u0, u1, 0.0, z1, -0.2, s)
		elif kind == "door":
			steel_door(k, f, u0, u1, 0.0, z1, -0.2)
		elif kind == "dark": # a loading hatch, half boarded
			k.interior(f, u0, u1, z0, z1, DEEP)
			boards(k, f, u0, u1, 0.75, z1, -0.12, s, lost=(2, 5))
	k.wall(f, 0.0, 8.0, 0.0, FLOOR, 0.0, CAST, holes=holes)
	n = 9
	k.extrude(f, [(-0.03, FLOOR - 0.30), (0.07, FLOOR - 0.30), (0.082, FLOOR - 0.288), (0.082, FLOOR - 0.03), (0.06, FLOOR), (-0.03, FLOOR + 0.01)], np.linspace(-0.07, 8.07, n), CAST, wobble=0.007, key="fl" + f.name)
	stain(f, 0.0, 8.0, FLOOR - 0.30, 0.6, 0.7)


def headhouse(k, f, lights, seed):
	holes = []
	for i, u in enumerate(lights):
		z0, z1 = 10.95, 11.55
		holes.append((u, u + 0.78, z0, z1))
		OPENINGS.append((f.name, u, u + 0.78, z0, z1))
		returns(k, f, u, u + 0.78, z0, z1, 0.0, DEEP)
		k.window(f, u, u + 0.78, z0, z1, -0.14, 3, 2, f"{seed}h{i}", gone=0.2, broken=0.2, vent=(0, 0, 3, 1) if i == 1 else None, tilt=-0.4)
		k.interior(f, u, u + 0.78, z0, z1, DEEP)
		stain(f, u - 0.02, u + 0.12, z0, 0.9, 0.9)
		stain(f, u + 0.66, u + 0.80, z0, 0.8, 0.8)
	k.wall(f, 0.0, 8.0, TOP, H, 0.0, CAST, holes=holes)
	k.extrude(f, [(-0.03, TOP), (0.05, TOP), (0.062, TOP + 0.012), (0.062, TOP + 0.20), (0.04, TOP + 0.235), (-0.03, TOP + 0.24)], np.linspace(-0.05, 8.05, 9), CAST, wobble=0.007, key="hh" + f.name)
	k.extrude(f, [(-0.03, 11.78), (0.09, 11.78), (0.105, 11.795), (0.105, 11.93), (0.09, 11.945), (-0.03, 11.97)], np.linspace(-0.09, 8.09, 9), CAST, wobble=0.006, key="ev" + f.name)
	stain(f, 0.0, 8.0, 11.78, 0.5, 0.6)
	stain(f, 0.0, 8.0, TOP, 2.2, 0.75)


def build(tessellate):
	k = start(H, 3, soot={n: (11.8, 0.4, 0.40) for n in FACES}, wet=[("front", 6.9, 0.4, 0.8), ("side", 2.67, 0.4, 0.9), ("rear", 5.33, 0.4, 0.7), ("west", 0.3, 0.4, 0.9)])
	low = {"front": [(0.62, 2.72, 2.40, "gate"), (3.30, 4.30, 2.24, "door"), (5.02, 7.30, 2.30, "window")],
		"side": [(0.70, 2.20, 2.30, "louvre"), (3.20, 4.80, 2.30, "louvre"), (5.75, 7.40, 2.46, "doors")],
		"rear": [(0.70, 2.90, 2.30, "window"), (3.75, 5.25, 2.30, "louvre"), (5.95, 7.45, 2.40, "dark")],
		"west": [(0.80, 1.80, 2.24, "door"), (2.60, 4.70, 2.30, "window"), (5.65, 7.42, 2.40, "gate")]}
	lights = {"front": (0.95, 2.35, 4.85, 6.25), "side": (1.6, 5.6), "rear": (0.95, 3.6, 6.25), "west": (2.35, 4.85)}
	for name, f in FACES.items():
		k.tag = name
		works_floor(k, f, low[name], name)
		bins(k, f, name)
		headhouse(k, f, lights[name], name)
	# Later things: a ladder in a valley, spouts, tie bolts, cables.
	f = FACES["side"]
	k.tag = "side"
	ladder(k, f, 2.63, 3.4, 12.35, H, d=-SAG + 0.03, w=0.38)
	f = FACES["front"]
	k.tag = "front"
	k.tube([f.at(5.18, -0.05, 10.2), f.at(5.18, 0.02, 9.9), f.at(5.18, -0.02, 6.6), f.at(5.18, 0.02, 3.4), f.at(5.18, 0.03, 2.75)], 0.105, 10, RUST, 0.3)
	for z in (9.2, 7.3, 5.4, 3.6):
		k.block(f, 5.18 - 0.14, 5.18 + 0.14, -0.40, 0.03, z, z + 0.05, RUST, density=0.3)
		stain(f, 5.25, 5.42, z, 1.0, 0.8, "rust")
	f = FACES["rear"]
	k.tag = "rear"
	pipe(k, f, 3.3, 0.2, 2.75)
	pipe(k, f, 7.86, 0.3, 11.7, hopper=True)
	f = FACES["west"]
	k.tag = "west"
	fuse_box(k, f, 2.2, 1.3, 0.0)
	cable(k, f, [(2.2, 1.76), (2.2, 2.68), (7.8, 2.66)], sag=0.03)
	SHELL["paint"].append(("west", 0.25, 7.75, 10.62, 11.70, 11.70, 0.8)) # faded band round the headhouse
	SHELL["paint"].append(("front", 0.25, 7.75, 10.62, 11.70, 11.70, 0.8))
	for name, u, z, w, h in (("front", 0.32, 1.5, 0.26, 0.7), ("front", 4.66, 1.0, 0.26, 0.5), ("side", 5.35, 1.6, 0.3, 0.55), ("rear", 3.05, 2.2, 0.22, 0.4), ("west", 7.68, 0.9, 0.3, 0.8), ("side", 7.0, 10.75, 0.6, 0.2), ("rear", 5.2, 11.2, 0.4, 0.5)):
		k.tag = name
		spall(k, FACES[name], u, z, w, h, 0.0, f"{name}{u}", upright=h > w)
	roof_deck(k, H, 41, patches=3)
	for name in FACES:
		f = FACES[name]
		k.tag = name
		k.extrude(f, [(-0.05, 11.97), (0.02, 11.97), (0.02, 12.10), (0.008, 12.112), (-0.24, 12.10), (-0.25, 12.0)], np.linspace(-0.02, 8.02, 7), CAST, wobble=0.01, key="up" + name)
	ground(k, [("front", 0.0, 0.60), ("front", 2.75, 3.28), ("front", 4.32, 8.0), ("side", 0.0, 5.7), ("side", 7.45, 8.0), ("rear", 0.0, 5.9), ("rear", 7.5, 8.0), ("west", 0.0, 0.78), ("west", 1.82, 5.6), ("west", 7.47, 8.0)],
		[("front", 6.9, 0.6, 0.9, "wet"), ("front", 5.4, 0.4, 0.5, "render"), ("side", 2.67, 0.5, 1.0, "wet"), ("side", 5.5, 0.6, 0.6, "render"), ("rear", 3.3, 0.4, 0.8, "wet"), ("rear", 7.86, 0.4, 0.8, "wet"),
			("rear", 1.5, 0.8, 0.4, "render"), ("west", 0.3, 0.4, 0.7, "wet"), ("west", 3.5, 0.9, 0.5, "render")], 41, slabs=4)
	return k
