"""Low motor workshop, 3 m: two vehicle bays under one rusted steel beam, an office window, sheet-clad yard side."""
from parts import *

H = 3.0
LOW = course(2.42)


def front(k, tessellate):
	f = FACES["front"]
	k.tag = "front"
	a, b = (0.55, 3.35), (3.86, 6.42) # the two vehicle bays
	win = (6.86, 7.60)
	h0 = opening(k, f, *a, 0.0, LOW, 0.0, BRICK, inner=False)
	h1 = opening(k, f, *b, 0.0, LOW, 0.0, BRICK)
	h2 = opening(k, f, *win, course(1.10), course(2.12), 0.0, BRICK)
	beam = course(LOW + 0.24)
	k.wall(f, 0.0, 8.0, 0.0, H, 0.0, BRICK, holes=[h0, h1, (0.30, 6.66, LOW, beam), h2], left="cornerwest", right="cornerfront")
	# Built-up steel beam over both bays: web, flanges, stiffeners and rivets.
	k.sheet(f, [[(0.30, -0.05, LOW), (6.66, -0.05, LOW)], [(0.30, -0.05, beam), (6.66, -0.05, beam)]], RUST, 0.9)
	for z in (LOW, beam - 0.022):
		k.block(f, 0.30, 6.66, -0.08, 0.026, z, z + 0.022, RUST, density=0.7)
	for i in range(13):
		u = 0.36 + i * 0.52
		k.block(f, u, u + 0.014, -0.05, 0.018, LOW + 0.022, beam - 0.022, RUST, density=0.4)
		for q in (-0.05, 0.065):
			k.stud(f, u + q, -0.05, LOW + 0.115, 0.013, 0.009, 5)
	stain(f, 0.36, 6.6, LOW, 0.55, 0.5, "rust")
	stain(f, 3.40, 3.82, LOW, 1.3, 0.9, "rust")
	garage_doors(k, f, a[0] + 0.02, a[1] - 0.02, LOW, -0.24, "gd")
	# Second bay: the shutter stopped half way up; it is dark behind.
	k.shutter(f, b[0] + 0.05, b[1] - 0.05, 0.86, LOW, -0.22, "gs")
	for u, s in ((b[0], 1), (b[1], -1)):
		k.block(f, min(u, u + s * 0.08), max(u, u + s * 0.08), -0.29, -0.16, 0.0, LOW, METAL, v0=0.27, density=0.5)
	for u in (a[0], a[1], b[0], b[1]): # cast iron wheel guards at the jambs
		s = -1 if u in (a[0], b[0]) else 1
		k.tube([f.at(u + s * 0.045, 0.05, -0.02), f.at(u + s * 0.045, 0.045, 0.30), f.at(u + s * 0.045, 0.0, 0.42)], 0.075, 7, RUST, 0.3)
	k.window(f, *win, course(1.10), course(2.12), -0.13, 3, 3, "gw", broken=0.2)
	grille(k, f, *win, course(1.10), course(2.12), -0.05)
	head(k, f, *win, course(2.12), 0.0, out=0.016, lap=0.12)
	sill(k, f, *win, -0.14, 0.06, course(1.10))
	k.block(f, 6.72, 6.78, 0.0, 0.05, 2.30, 2.52, RUST, density=0.4)
	cable(k, f, [(6.75, 2.75), (6.75, 2.30)])
	SHELL["paint"].append(("front", 0.30, 6.66, 2.70, 2.95, 2.95, 0.9)) # where the name of the firm was painted out


def side(k, tessellate):
	f = FACES["side"]
	k.tag = "side"
	w = lintel_window(k, f, 1.05, 3.85, course(1.05), course(2.12), SIDE, 8, 3, "gs1", vent=(2, 0, 5, 2), tilt=-0.32, broken=0.22, gone=0.1)
	d = opening(k, f, 5.05, 6.05, 0.0, course(2.18), SIDE, COMMON, inner=False)
	head(k, f, 5.05, 6.05, d[3], SIDE)
	steel_door(k, f, 5.05, 6.05, 0.0, d[3], -0.22)
	k.wall(f, 0.0, 8.0, 0.0, H, SIDE, COMMON, holes=[w, d], left="cornerfront", right="cornerside")
	k.coat(f, 4.05, 8.02, 0.0, 2.72, SIDE, 0.028, 77, tessellate, level=0.05, holes=[(5.05, 6.05, 0.0, d[3] + 0.225)], flush="r", hurt=[(7.6, 0.6, 0.5, 1.4), (4.5, 1.9, 0.35, 0.9)])
	pipe(k, f, 4.42, 0.2, 2.80, hopper=True)
	fuse_box(k, f, 6.55, 1.35, SIDE + 0.028)
	cable(k, f, [(6.55, 1.82, SIDE + 0.03), (6.55, 2.78, SIDE + 0.03)])


def rear(k, tessellate):
	f = FACES["rear"]
	k.tag = "rear"
	holes = [lintel_window(k, f, u, u + 0.95, course(1.62), course(2.24), SIDE, 3, 2, f"gr{i}", gone=0.15) for i, u in enumerate((0.75, 6.05))]
	holes.append(blocked(k, f, 3.15, 4.75, 0.0, course(2.2), SIDE, "gb", BRICK))
	head(k, f, 3.15, 4.75, course(2.2), SIDE, h=0.2)
	for i, u in enumerate((0.75, 6.05)): grille(k, f, u, u + 0.95, course(1.62), course(2.24), -0.07)
	k.wall(f, 0.0, 8.0, 0.0, H, SIDE, COMMON, holes=holes, left="cornerside", right="cornerrear")
	for u in (2.35, 5.25): # buttresses that were added when the wall began to lean
		k.block(f, u, u + 0.46, SIDE, 0.10, 0.0, 1.62, COMMON, v0=-1.62 / TILE[COMMON], density=0.8, shift=u / TILE[COMMON])
		k.extrude(f, [(SIDE, 1.62), (0.10, 1.62), (0.112, 1.64), (SIDE, 1.94)], [u - 0.02, u + 0.23, u + 0.48], CONCRETE, v0=0.46, wobble=0.006)
	pipe(k, f, 1.98, 0.9, 2.80, hopper=True)
	vent(k, f, 5.86 - 1.0, 5.86 - 0.62, course(2.36), course(2.7), SIDE + 0.03)


def west(k):
	f = FACES["west"]
	k.tag = "west"
	k.wall(f, 0.0, 8.0, 0.0, H, SIDE, COMMON, left="cornerrear", right="cornerwest")
	end = cladding(k, f, 0.42, 7.05, 0.34, 2.82, SIDE, 5, lost=((0, 6), (1, 2)), sheet_h=1.45)
	for z in (0.98, 2.05): # rail that held a hoarding
		k.bar(f.at(0.5, 0.115, z), f.at(end - 0.1, 0.112, z - 0.02), 0.05, 0.03, f.n, RUST, 0.3, density=0.5)
	pipe(k, f, 7.52, 0.2, 2.80, hopper=True)


def build(tessellate):
	k = start(H, 1, soot={n: (2.98, 0.22, 0.42) for n in FACES}, wet=[("side", 4.42, 0.25, 0.6), ("rear", 1.98, 0.35, 0.9), ("west", 7.52, 0.25, 0.5)],
		coats=[dict(face="side", seed=1900, tide=0.8, patch=(6.85, 7.55, 1.5, 2.2), cracks=((5.05, 2.4, -2.6, 0.8), (6.05, 2.4, -0.5, 1.3), (6.55, 1.35, -1.7, 1.0)))])
	k.coarse = False
	front(k, tessellate)
	corner(k, H, BRICK, 0.0)
	k.coarse = True
	side(k, tessellate)
	rear(k, tessellate)
	west(k)
	k.coarse = False
	roof_deck(k, H, 21, along="y", patches=4)
	for name in FACES:
		coping(k, name, H + 0.02, missing={"front": (5,), "side": (), "rear": (1, 2), "west": (6,)}[name], h=0.085, layer=CAST)
	k.tag = "roof"
	for u, v in ((-2.9, 2.7),): # stove pipe
		k.tube([(u, v, H), (u, v, H + 0.55)], 0.07, 8, RUST, 0.3)
		k.tube([(u, v, H + 0.60), (u, v, H + 0.64)], 0.13, 8, RUST, 0.3)
	ground(k, [("front", 0.0, 0.52), ("front", 3.38, 3.84), ("front", 6.45, 8.0), ("side", 0.0, 5.02), ("side", 6.08, 8.0), ("rear", 0.0, 8.0), ("west", 0.0, 8.0)],
		[("front", 7.6, 0.5, 0.8, "wet"), ("front", 3.6, 0.3, 0.5, "brick"), ("side", 4.42, 0.4, 1.0, "wet"), ("side", 7.6, 0.5, 1.0, "render"), ("side", 4.6, 0.4, 0.5, "render"),
			("rear", 1.98, 0.5, 1.2, "wet"), ("rear", 5.3, 0.6, 0.7, "brick"), ("rear", 3.9, 0.7, 0.4, "wet"), ("west", 7.52, 0.4, 0.8, "wet"), ("west", 5.8, 0.5, 0.6, "brick"), ("west", 1.5, 0.9, 0.4, "wet")], 21, slabs=4)
	return k
