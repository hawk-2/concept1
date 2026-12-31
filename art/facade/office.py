"""Works office, 6 m: a rendered two-storey front with pilasters and a moulded cornice, half its coat gone to the brick."""
from parts import *
from pump import surround

H = 6.0
WALL = -0.05
COAT = 0.034
EAVE = 5.52
ORDER = {"front": "cornerwest", "side": "cornerfront", "rear": "cornerside", "west": "cornerrear"}


def cornice(k, f):
	k.extrude(f, [(-0.06, EAVE), (0.03, EAVE), (0.036, EAVE + 0.05), (0.075, EAVE + 0.075), (0.09, EAVE + 0.13), (0.14, EAVE + 0.16), (0.141, EAVE + 0.23), (0.13, EAVE + 0.25), (-0.06, EAVE + 0.29)],
		np.linspace(-0.13, 8.13, 22), CONCRETE, v0=0.335, wobble=0.010, key="corn" + f.name)
	stain(f, 0.0, 8.0, EAVE, 0.7, 0.6)


def face(k, name, openings, tessellate, seed, hurt, tint, pilasters=()):
	f = FACES[name]
	k.tag = name
	holes = []
	for i, (u0, u1, z0, z1, kind) in enumerate(openings):
		z0, z1 = course(z0), course(z1)
		inner = kind in ("sash", "boards", "tall")
		rise = 0.15 if kind == "tall" else 0.0
		holes.append(opening(k, f, u0, u1, z0, z1, WALL, COMMON, inner=inner))
		s = f"{name}{i}"
		if kind != "bare": surround(k, f, u0, u1, z0, z1, 0.14)
		if inner:
			k.window(f, u0, u1, z0, z1, -0.20, 3 if u1 - u0 < 1.2 else 4, 5 if z1 - z0 > 1.5 else 4, s, vent=(0, 2, 3, 4) if rnd(s) < 0.3 else None, tilt=-0.3, broken=0.10 + 0.2 * rnd(s, "b"), gone=0.05 + 0.12 * rnd(s, "g"))
		if kind == "boards": boards(k, f, u0, u1, z0, z1, -0.10, s, lost=(2, 6))
		if kind == "closed" or kind == "bare": k.wall(f, u0, u1, z0, z1, WALL - 0.05, BRICK if kind == "closed" else COMMON)
		if kind == "door": steel_door(k, f, u0, u1, 0.0, z1, -0.24)
		if kind == "gate": timber_doors(k, f, u0, u1, 0.0, z1, -0.22, s)
		if z0 > 0.1: sill(k, f, u0 - 0.04, u1 + 0.04, -0.2, WALL + COAT + 0.07, z0)
	k.wall(f, 0.0, 8.0, 0.0, H + 0.02, WALL, COMMON, holes=holes, left=ORDER[name], right="corner" + name)
	k.jamb(f, 8.0, 0.0, H, WALL, WALL - 0.03, COMMON, 1, "corner" + name)
	cut = [(a, b, c, course(d)) for a, b, c, d, _ in openings] + [(a + 0.03 * (a > 0), b - 0.03 * (b < 8), 0.0, EAVE + 0.02) for a, b in pilasters]
	k.tint = tint
	k.coat(f, 0.018, 7.982, 0.0, EAVE + 0.02, WALL, COAT, seed, tessellate, level=0.24, holes=cut, flush="lrt", hurt=hurt, rot=1.3)
	k.tint = 1.0
	cornice(k, f)
	return f


def build(tessellate):
	k = start(H, 5, soot={n: (EAVE, 0.4, 0.5) for n in FACES}, wet=[("front", 7.6, 0.5, 0.7), ("side", 0.5, 0.4, 0.7), ("rear", 7.3, 0.5, 1.0), ("west", 4.0, 0.6, 0.6)],
		coats=[dict(face="front", seed=5100, cracks=((2.9, 3.6, -1.9, 1.4), (5.2, 3.1, -1.1, 1.6), (1.2, 3.5, -1.4, 0.9), (6.9, 5.2, -1.7, 1.2))),
			dict(face="side", seed=5200, tide=1.2, patch=(2.9, 4.3, 0.6, 2.3), cracks=((1.9, 3.4, -1.9, 2.2), (6.1, 3.4, -1.0, 1.7))),
			dict(face="rear", seed=5300, tide=1.3, cracks=((3.0, 5.2, -1.6, 3.0), (5.4, 3.0, -2.0, 1.4))),
			dict(face="west", seed=5400, patch=(5.2, 6.9, 3.1, 4.2), cracks=((2.0, 3.2, -1.3, 1.9), (6.3, 2.9, -2.1, 1.3)))])
	pil = [(0.0, 0.52), (2.56, 2.98), (5.02, 5.44), (7.48, 8.0)]
	f = face(k, "front", [(1.02, 2.06, 0.90, 2.45, "sash"), (3.46, 4.54, 0.0, 2.55, "door"), (5.94, 6.98, 0.90, 2.45, "boards"),
		(1.02, 2.06, 3.62, 5.12, "sash"), (3.46, 4.54, 3.62, 5.12, "sash"), (5.94, 6.98, 3.62, 5.12, "sash")], tessellate, 71,
		[(7.2, 1.6, 0.9, 1.7), (5.7, 3.1, 0.5, 1.2), (1.5, 3.2, 0.4, 0.9), (0.9, 0.4, 0.5, 0.9)], 1.0, pil)
	for a, b in pil: # giant order, simple caps
		k.tint = 0.96
		k.extrude(f, [(WALL, 0.0), (0.045, 0.0), (0.045, 0.60), (0.022, 0.63), (0.022, 5.30), (0.05, 5.33), (0.05, 5.50), (WALL, 5.52)], [a, (a + b) / 2, b], CAST, density=0.9, caps=False)
		for u, s in ((a, -1), (b, 1)):
			k.sheet(f, [[(u, -0.02, z), (u, d, z)] for z, d in ((0.0, 0.045), (0.60, 0.045), (0.63, 0.022), (5.30, 0.022), (5.33, 0.05), (5.50, 0.05))], CAST, 0.9, out=f.r * s)
		k.tint = 1.0
	band(k, f, -0.01, 8.01, 2.92, 0.17, 0.055, d=0.0)
	k.block(f, 3.10, 4.90, -0.03, 0.14, 2.66, 2.76, CONCRETE, v0=0.335, density=0.7, bevel=0.01) # flat hood over the door
	for u in (3.2, 4.8):
		k.extrude(f, [(-0.03, 2.40), (0.02, 2.42), (0.09, 2.56), (0.11, 2.66), (-0.03, 2.66)], [u - 0.05, u + 0.05], CONCRETE, 0.46, density=0.5)
	stain(f, 3.1, 4.9, 2.66, 0.6, 0.6)
	f = face(k, "side", [(0.95, 1.9, 3.62, 4.97, "sash"), (3.4, 4.35, 3.62, 4.97, "closed"), (5.95, 6.9, 3.62, 4.97, "sash"), (5.3, 6.9, 1.1, 2.3, "sash"), (0.95, 1.9, 1.1, 2.3, "closed")], tessellate, 72,
		[(2.6, 2.4, 0.9, 1.5), (0.4, 1.0, 0.7, 1.4), (7.4, 3.0, 0.6, 1.1)], 0.95)
	pipe(k, f, 0.45, 0.2, 5.45, hopper=True)
	for u in (2.65, 5.1): tie_plate(k, f, u, 3.06, WALL + COAT)
	f = face(k, "rear", [(3.2, 4.7, 0.0, 2.4, "gate"), (1.0, 1.95, 3.75, 4.85, "sash"), (5.6, 6.55, 3.75, 4.85, "boards"), (5.75, 6.4, 1.5, 2.2, "sash")], tessellate, 73,
		[(7.2, 1.2, 1.2, 2.0), (2.2, 1.0, 0.8, 1.3), (4.0, 3.3, 0.8, 1.2), (0.3, 4.6, 0.6, 1.0)], 0.86)
	pipe(k, f, 7.35, 1.6, 5.45, hopper=True)
	k.tube([f.at(2.45, 0.02, 2.75), f.at(2.45, 0.05, 2.9), f.at(2.45, 0.05, 6.5)], 0.075, 8, RUST, 0.3)
	for z in (3.6, 5.1):
		k.block(f, 2.34, 2.56, WALL + COAT, 0.05, z, z + 0.05, RUST, density=0.3)
		stain(f, 2.36, 2.54, z, 0.9, 0.8, "rust")
	f = face(k, "west", [(1.3, 2.25, 0.95, 2.35, "boards"), (5.6, 6.55, 0.0, 2.3, "bare"), (1.3, 2.25, 3.62, 4.97, "sash"), (3.5, 4.45, 3.62, 4.97, "sash")], tessellate, 74,
		[(4.0, 1.0, 0.9, 1.5), (6.1, 2.9, 0.6, 1.2), (7.7, 5.0, 0.6, 1.0)], 0.97)
	cable(k, f, [(0.3, 5.3), (0.3, 2.7), (4.9, 2.66), (4.9, 1.9)])
	fuse_box(k, f, 4.9, 1.45, WALL + COAT, foot=False)
	roof_deck(k, H, 61, patches=4)
	for name in FACES:
		f = FACES[name]
		k.tag = name
		k.wall(f, 0.0, 8.0, EAVE + 0.27, H + 0.03, -0.03, COMMON)
		coping(k, name, H + 0.03, missing={"front": (), "side": (3,), "rear": (6, 7), "west": (2,)}[name])
	k.tag = "roof"
	k.block(FACES["rear"], 2.05, 2.85, -0.62, -0.02, H, H + 0.17, COMMON, v0=0, density=0.5) # stump of a chimney, too low to hide anyone
	k.block(FACES["rear"], 1.99, 2.91, -0.68, 0.03, H + 0.17, H + 0.24, CONCRETE, v0=0.335, density=0.5, bevel=0.012)
	k.sheet(FACES["rear"], [[(1.99, 0.03, H + 0.244), (2.91, 0.03, H + 0.244)], [(1.99, -0.68, H + 0.244), (2.91, -0.68, H + 0.244)]], CONCRETE, 0.4, out=UP)
	ground(k, [("front", 0.0, 3.42), ("front", 4.58, 8.0), ("side", 0.0, 8.0), ("rear", 0.0, 3.18), ("rear", 4.72, 8.0), ("west", 0.0, 8.0)],
		[("front", 7.3, 0.7, 1.1, "render"), ("front", 1.2, 0.6, 0.6, "wet"), ("side", 0.45, 0.5, 1.0, "wet"), ("side", 2.6, 0.9, 0.9, "render"), ("side", 6.3, 0.8, 0.4, "wet"), ("rear", 7.3, 0.7, 1.3, "wet"),
			("rear", 6.4, 0.7, 0.9, "render"), ("rear", 2.2, 0.7, 0.8, "render"), ("west", 4.0, 0.9, 0.9, "render"), ("west", 6.1, 0.6, 0.5, "brick"), ("west", 1.7, 0.6, 0.5, "wet")], 61, slabs=5)
	return k
