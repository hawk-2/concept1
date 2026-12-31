"""Pump house and switch room, 3 m: rendered brick under a flat concrete roof slab; louvred plant doors, tall narrow lights."""
from parts import *

H = 3.0
WALL = -0.05 # brick; the coat brings it out to the plane
COAT = 0.034
SLAB = 2.70


def surround(k, f, u0, u1, z0, z1, w=0.13):
	"""Moulded cement frame round an opening."""
	d = WALL + COAT
	for a, b, lo, hi in ((u0 - w, u0, z0, z1), (u1, u1 + w, z0, z1), (u0 - w, u1 + w, z1, z1 + w)):
		k.block(f, a, b, d - 0.03, d + 0.028, lo, hi, CONCRETE, v0=0.46, density=0.6, bevel=0.007)


def slab(k, f):
	k.extrude(f, [(-0.08, SLAB), (0.125, SLAB), (0.14, SLAB + 0.014), (0.14, SLAB + 0.22), (0.12, SLAB + 0.24), (-0.05, SLAB + 0.27)], np.linspace(-0.13, 8.13, 10), CAST, wobble=0.008, key="slab" + f.name)
	stain(f, 0.0, 8.0, SLAB, 0.45, 0.32)


def face(k, name, openings, tessellate, seed, hurt, tint):
	"""openings: (u0, u1, z0, z1, kind)."""
	f = FACES[name]
	k.tag = name
	holes = []
	for i, (u0, u1, z0, z1, kind) in enumerate(openings):
		z0, z1 = course(z0), course(z1)
		deep = kind in ("light", "bars")
		holes.append(opening(k, f, u0, u1, z0, z1, WALL, COMMON, inner=deep))
		s = f"{name}{i}"
		surround(k, f, u0, u1, z0, z1)
		if kind == "light":
			k.window(f, u0, u1, z0, z1, -0.19, 2 if u1 - u0 < 0.9 else 4, 5 if z1 - z0 > 1.2 else 2, s, broken=0.2, gone=0.1)
		elif kind == "bars":
			k.window(f, u0, u1, z0, z1, -0.21, 3, 2, s, broken=0.3, gone=0.15)
			grille(k, f, u0, u1, z0, z1, -0.12)
		elif kind == "louvres":
			louvre_doors(k, f, u0, u1, 0.0, z1, -0.2, s)
		elif kind == "blades":
			louvre(k, f, u0, u1, z0, z1, -0.13)
			stain(f, u0, u1, z0, 0.7, 0.8, "rust")
		elif kind == "door":
			steel_door(k, f, u0, u1, 0.0, z1, -0.22)
		elif kind == "closed":
			k.wall(f, u0, u1, z0, z1, WALL - 0.05, BRICK)
		if z0 > 0.1: sill(k, f, u0 - 0.02, u1 + 0.02, -0.2, WALL + COAT + 0.06, z0)
	k.wall(f, 0.0, 8.0, 0.0, SLAB + 0.05, WALL, COMMON, holes=holes, left={"front": "cornerwest", "side": "cornerfront", "rear": "cornerside", "west": "cornerrear"}[name], right="corner" + name)
	k.jamb(f, 8.0, 0.0, SLAB, WALL, WALL - 0.03, COMMON, 1, "corner" + name)
	k.tint = tint
	k.coat(f, -(WALL + COAT) * 0 + 0.018, 7.982, 0.0, SLAB, WALL, COAT, seed, tessellate, level=0.26, holes=[(a, b, c, course(d)) for a, b, c, d, _ in openings], flush="lrt", hurt=hurt, rot=1.7)
	k.tint = 1.0
	slab(k, f)


def build(tessellate):
	k = start(H, 4, soot={n: (SLAB, 0.22, 0.34) for n in FACES}, wet=[("front", 7.7, 0.4, 0.5), ("side", 3.4, 0.5, 0.7), ("rear", 0.4, 0.4, 0.9), ("west", 5.0, 0.4, 0.5)],
		coats=[dict(face="front", seed=4100, tide=0.6, cracks=((2.75, 2.38, -2.5, 1.2), (5.25, 2.38, -0.6, 1.0), (1.55, 2.2, 1.9, 0.5), (6.35, 0.8, -1.9, 0.8))),
			dict(face="side", seed=4200, tide=0.9, patch=(5.6, 7.3, 0.9, 2.1), cracks=((1.5, 2.2, -1.2, 1.7), (4.4, 1.5, -2.0, 1.2))),
			dict(face="rear", seed=4300, tide=1.0, cracks=((2.4, 2.4, -1.9, 1.8), (6.0, 2.6, -1.4, 2.0))),
			dict(face="west", seed=4400, tide=0.7, patch=(0.6, 1.5, 0.3, 1.5), cracks=((3.6, 2.5, -1.6, 1.9),))])
	face(k, "front", [(2.90, 5.10, 0.0, 2.32, "louvres"), (1.05, 1.60, 0.85, 2.32, "light"), (6.30, 6.85, 0.85, 2.32, "light")], tessellate, 61, [(7.7, 0.5, 0.6, 1.6), (0.3, 1.4, 0.35, 1.1), (2.6, 0.3, 0.3, 0.8)], 1.0)
	face(k, "side", [(0.9, 1.9, 0.0, 2.24, "door"), (3.0, 3.85, 1.5, 2.2, "blades"), (4.6, 5.45, 1.5, 2.2, "blades"), (6.2, 7.05, 1.5, 2.2, "closed")], tessellate, 62, [(3.4, 0.7, 0.9, 1.6), (7.8, 2.2, 0.4, 1.1)], 0.94)
	face(k, "rear", [(1.4, 2.6, 1.55, 2.2, "bars"), (5.2, 6.4, 1.55, 2.2, "bars")], tessellate, 63, [(0.4, 0.8, 0.9, 1.9), (4.0, 1.4, 0.7, 1.4), (7.4, 0.4, 0.5, 0.9)], 0.9)
	face(k, "west", [(1.9, 2.45, 0.85, 2.32, "light"), (3.4, 3.95, 0.85, 2.32, "light"), (5.7, 7.1, 0.0, 2.24, "louvres")], tessellate, 64, [(5.0, 0.6, 0.6, 1.4), (0.2, 0.7, 0.5, 1.3)], 0.98)
	f = FACES["rear"]
	k.tag = "rear"
	pipe(k, f, 0.42, 0.7, 2.62)
	k.tube([f.at(3.3, 0.05, 0.0), f.at(3.3, 0.05, 1.25), f.at(4.4, 0.05, 1.32), f.at(4.4, 0.05, 2.62)], 0.055, 8, METAL, 0.27) # risers of the old main
	k.tube([f.at(3.55, 0.05, 0.0), f.at(3.55, 0.05, 1.0), f.at(4.68, 0.05, 1.06), f.at(4.68, 0.05, 2.62)], 0.055, 8, RUST, 0.27)
	f = FACES["side"]
	k.tag = "side"
	pipe(k, f, 3.42 - 1.05, 0.2, 2.62)
	fuse_box(k, f, 4.22, 1.0, WALL + COAT, w=0.4, h=0.55)
	f = FACES["west"]
	k.tag = "west"
	cable(k, f, [(0.3, 2.5), (5.4, 2.48), (5.4, 1.2)])
	f = FACES["front"]
	k.tag = "front"
	k.block(f, 3.72, 4.28, WALL + COAT, 0.0, 2.50, 2.66, METAL, v0=0.17, density=0.8, bevel=0.008) # blank enamel plate
	roof_deck(k, H, 51, along="y", patches=2, edge=0.12, fillet=0.03)
	k.tag = "roof"
	for name, f in FACES.items(): # raised rim of the slab
		k.sheet(f, [[(-0.12, 0.12, H - 0.06), (8.12, 0.12, H - 0.06)], [(-0.02, -0.02, H + 0.05), (8.02, -0.02, H + 0.05)], [(0.12, -0.14, H + 0.04), (7.88, -0.14, H + 0.04)]], CAST, 0.5, out=UP + f.n * 0.1)
	for u, v in ((-2.7, -2.6), (2.7, 2.9)): # mushroom vents
		k.tube([(u, v, H), (u, v, H + 0.28)], 0.10, 8, METAL, 0.27)
		k.tube([(u, v, H + 0.27), (u, v, H + 0.30), (u, v, H + 0.36)], 0.19, 10, METAL, 0.27)
	ground(k, [("front", 0.0, 2.86), ("front", 5.14, 8.0), ("side", 0.0, 0.88), ("side", 1.92, 8.0), ("rear", 0.0, 8.0), ("west", 0.0, 5.66), ("west", 7.14, 8.0)],
		[("front", 7.6, 0.6, 1.0, "render"), ("front", 0.4, 0.4, 0.5, "render"), ("front", 1.8, 0.6, 0.5, "wet"), ("side", 3.0, 0.9, 1.0, "render"), ("side", 2.4, 0.3, 0.9, "wet"), ("side", 6.6, 0.7, 0.4, "wet"),
			("rear", 0.42, 0.6, 1.2, "wet"), ("rear", 4.0, 0.8, 0.9, "render"), ("rear", 6.9, 0.7, 0.5, "wet"), ("west", 5.0, 0.5, 0.8, "render"), ("west", 2.8, 0.7, 0.6, "wet")], 51, slabs=4)
	return k
