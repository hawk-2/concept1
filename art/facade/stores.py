"""Goods store, 6 m: flat walls of pale worn brick, stone quoins, small high windows, one arched cart gate."""
from parts import *

H = 6.0
STRING = 3.12
EAVE = course(5.55)
ORDER = {"front": "cornerwest", "side": "cornerfront", "rear": "cornerside", "west": "cornerrear"}


def quoins(k, f, ends=(0, 1)):
	"""Dressed corner stones, long and short in turn, some split."""
	z, i = course(0.52), 0
	while z < EAVE - 0.2:
		for e in ends:
			w = (0.42 if i % 2 else 0.26) - 0.012 * rnd(f.name, e, i)
			a, b = (-0.012, w) if e == 0 else (8.0 - w, 8.012)
			if rnd(f.name, e, i, "lost") > 0.07:
				k.tint = 0.80 + 0.22 * rnd(f.name, e, i, "tone")
				k.block(f, a, b, -0.03, 0.013 + 0.007 * rnd(f.name, i, e), z + 0.006, z + 4 * CH - 0.006, CAST, density=0.7, bevel=0.008)
				k.tint = 1.0
		z += 4 * CH
		i += 1


def face(k, name, windows, gates=(), low=()):
	f = FACES[name]
	k.tag = name
	holes = []
	for i, (u0, u1, z0, z1, kind) in enumerate(windows):
		s = f"{name}{i}"
		z0, z1 = course(z0), course(z1)
		h = opening(k, f, u0, u1, z0, z1, 0.0, PALE, rise=0.11, inner=kind in ("sash", "bars"))
		holes.append(h)
		if kind in ("sash", "bars"):
			k.window(f, u0, u1, z0, z1, -0.14, 3, 4 if z1 - z0 > 1.1 else 2, s, vent=(0, 1, 3, 3) if rnd(s, "v") < 0.35 and kind == "sash" else None, tilt=-0.35, broken=0.1 + 0.2 * rnd(s, "b"), gone=0.05 + 0.1 * rnd(s, "g"))
		if kind == "bars": grille(k, f, u0, u1, z0, z1 - 0.05, -0.05)
		if kind == "brick":
			k.tint = 1.1
			k.wall(f, u0, u1, z0, z1, -0.07, COMMON)
			k.tint = 1.0
		if kind == "shut": timber_doors(k, f, u0, u1, z0, z1, -0.12, s)
		sill(k, f, u0, u1, -0.15, 0.06, z0)
	for i, (u0, u1, z1, kind) in enumerate(gates):
		s = f"{name}g{i}"
		wide = u1 - u0 > 1.6
		h = opening(k, f, u0, u1, 0.0, course(z1), 0.0, PALE, rise=0.34 if wide else 0.10, inner=False)
		holes.append(h)
		if kind == "timber": timber_doors(k, f, u0, u1, 0.0, course(z1), -0.24, s)
		elif kind == "steel": steel_door(k, f, u0, u1, 0.0, course(z1), -0.2)
		elif kind == "brick":
			k.tint = 1.08
			k.wall(f, u0, u1, 0.0, course(z1), -0.08, BRICK)
			k.tint = 1.0
		if wide: # iron bound guard stones
			for u, q in ((u0, -1), (u1, 1)):
				k.tube([f.at(u + q * 0.10, 0.02, -0.02), f.at(u + q * 0.10, 0.02, 0.44), f.at(u + q * 0.10, -0.03, 0.56)], 0.105, 8, CONCRETE, 0.5)
	k.wall(f, 0.0, 8.0, 0.0, H + 0.02, 0.0, PALE, holes=holes, left=ORDER[name], right="corner" + name)
	cuts = sorted((g[0], g[1]) for g in gates)
	at = -0.03
	for a, b in cuts + [(8.03, 8.03)]: # stone base course
		if a - at > 0.1:
			n = max(1, int(round((a - 0.24 * (a < 8) - at) / 0.85)))
			k.extrude(f, [(-0.03, 0.0), (0.045, 0.0), (0.045, 0.45), (0.034, 0.475), (-0.03, 0.52)], np.linspace(at, a - (0.21 if a < 8 and b - a > 1.6 else 0.0), n + 1), CAST, wobble=0.012, key=f"base{name}{at}")
		at = b + (0.21 if b - a > 1.6 else 0.0)
	band(k, f, -0.02, 8.02, STRING, 0.15, 0.05)
	quoins(k, f)
	k.dentils(f, 0.05, 7.95, EAVE, 0.0, 0.055, BRICK)
	z = EAVE + 2 * CH
	k.extrude(f, [(-0.05, z), (0.07, z), (0.085, z + 0.03), (0.125, z + 0.05), (0.14, z + 0.07), (0.14, z + 0.14), (0.12, z + 0.155), (-0.05, z + 0.19)], np.linspace(-0.12, 8.12, 21), CONCRETE, v0=0.335, wobble=0.011, key="st" + name)
	stain(f, 0.0, 8.0, z, 0.6, 0.6)
	return f


def build(tessellate):
	k = start(H, 6, soot={n: (EAVE, 0.4, 0.5) for n in FACES}, wet=[("front", 0.55, 0.3, 0.6), ("side", 7.4, 0.3, 0.9), ("rear", 4.0, 0.4, 0.6), ("west", 0.55, 0.3, 0.5)],
		paint=[("front", 0.5, 7.5, 5.02, 5.44, 5.44, 0.9)],
		coats=[dict(face="rear", seed=6300, tide=0.9, cracks=((2.0, 2.8, -1.4, 2.0), (6.2, 2.6, -1.8, 1.6)))])
	k.coarse = False
	f = face(k, "front", [(1.0, 1.85, 3.72, 4.88, "sash"), (2.72, 3.57, 3.72, 4.88, "sash"), (4.43, 5.28, 3.72, 4.88, "brick"), (6.15, 7.0, 3.72, 4.88, "sash"), (0.95, 1.85, 1.35, 2.25, "bars"), (6.2, 7.1, 1.35, 2.25, "bars")], [(2.95, 5.05, 2.62, "timber")])
	pipe(k, f, 0.55, 0.3, 5.45)
	for u in (2.28, 4.0, 5.72): tie_plate(k, f, u, 3.42)
	k.coarse = True
	f = face(k, "side", [(1.3, 2.15, 3.72, 4.88, "sash"), (5.85, 6.7, 3.72, 4.88, "sash"), (5.6, 6.5, 1.35, 2.25, "bars"), (3.45, 4.55, 3.42, 5.0, "shut")], [(1.2, 2.2, 2.25, "steel")])
	pipe(k, f, 7.4, 1.4, 5.45, hopper=True)
	k.block(f, 3.38, 4.62, -0.1, 0.03, 3.30, 3.42, RUST, density=0.7, bevel=0.006)
	stain(f, 3.4, 4.6, 3.3, 0.8, 0.8, "rust")
	f = face(k, "rear", [(0.95, 1.8, 3.72, 4.88, "brick"), (3.55, 4.4, 3.72, 4.88, "sash"), (6.1, 6.95, 3.72, 4.88, "sash")], [(2.6, 3.6, 2.2, "brick")])
	k.coat(f, 0.45, 2.36, 0.52, 3.10, 0.0, 0.024, 631, tessellate, level=0.10, flush="t", hurt=[(1.0, 0.8, 0.5, 0.8)])
	k.coat(f, 3.85, 7.56, 0.52, 3.10, 0.0, 0.024, 632, tessellate, level=0.16, flush="t", hurt=[(5.0, 0.9, 0.9, 1.0), (7.0, 2.6, 0.5, 0.8)])
	pipe(k, f, 2.45, 0.2, 5.45, hopper=True)
	ladder(k, f, 5.2, 2.6, 6.4, H, d=0.0)
	f = face(k, "west", [(1.3, 2.15, 3.72, 4.88, "sash"), (3.6, 4.45, 3.72, 4.88, "sash"), (5.85, 6.7, 3.72, 4.88, "brick"), (5.85, 6.75, 1.35, 2.25, "bars"), (3.55, 4.45, 1.35, 2.25, "brick")])
	pipe(k, f, 0.55, 0.3, 5.45, hopper=True)
	cable(k, f, [(0.9, 2.95), (7.4, 2.92)])
	k.coarse = False
	corner(k, H, PALE, 0.0)
	roof_deck(k, H, 71, along="y", patches=4)
	for name in FACES:
		coping(k, name, H + 0.02, missing={"front": (6,), "side": (1, 2), "rear": (), "west": (4,)}[name], h=0.08)
	k.tag = "roof"
	k.tube([(2.9, -2.6, H), (2.9, -2.6, H + 0.6)], 0.08, 8, RUST, 0.3)
	k.tube([(2.9, -2.6, H + 0.66), (2.9, -2.6, H + 0.70)], 0.15, 8, RUST, 0.3)
	ground(k, [("front", 0.0, 2.72), ("front", 5.28, 8.0), ("side", 0.0, 1.18), ("side", 2.22, 8.0), ("rear", 0.0, 8.0), ("west", 0.0, 8.0)],
		[("front", 0.55, 0.5, 0.9, "wet"), ("front", 6.6, 0.8, 0.5, "brick"), ("side", 7.4, 0.5, 1.2, "wet"), ("side", 4.0, 0.9, 0.7, "brick"), ("rear", 2.45, 0.5, 0.8, "wet"), ("rear", 5.0, 0.9, 1.0, "render"),
			("rear", 1.0, 0.5, 0.6, "render"), ("west", 0.55, 0.4, 0.8, "wet"), ("west", 5.0, 1.0, 0.5, "brick")], 71, slabs=4)
	return k
