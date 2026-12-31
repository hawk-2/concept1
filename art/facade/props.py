"""Loose pieces sharing one atlas: the looks of the arena's roof and street props at their exact sizes,
and later additions that keep two buildings of one kind apart. Additions hang on a wall plane at y = 0, front to -y."""
from parts import *

H = 3.0


def box(w, d):
	return [Face("loose", (-w / 2, -d / 2, 0), (1, 0, 0), (0, -1, 0)), Face("loose", (w / 2, -d / 2, 0), (0, 1, 0), (1, 0, 0)),
		Face("loose", (w / 2, d / 2, 0), (-1, 0, 0), (0, 1, 0)), Face("loose", (-w / 2, d / 2, 0), (0, -1, 0), (-1, 0, 0))]


def lid(k, w, d, z0, z1, layer, over=0.0):
	"""Flat slab closing a box; its edges a little worn."""
	b = 0.012
	for f, l in zip(box(w + over * 2, d + over * 2), (w, d, w, d)):
		l += over * 2
		k.sheet(f, [[(0, 0, z0), (l, 0, z0)], [(0, 0, z1 - b), (l, 0, z1 - b)], [(b, -b, z1), (l - b, -b, z1)]], layer, 0.8, out=f.n + UP * 0.2)
	x, y = w / 2 + over - b, d / 2 + over - b
	top = Face("loose", (-x, -y, 0), (1, 0, 0), (0, 0, 1))
	k.patch([[(-x, -y, z1), (x, -y, z1)], [(-x, y, z1), (x, y, z1)]], [[(0.1, 0.9), (0.1 + 2 * x / TILE[layer], 0.9)], [(0.1, 0.9 - 2 * y / TILE[layer]), (0.1 + 2 * x / TILE[layer], 0.9 - 2 * y / TILE[layer])]], layer, UP, density=0.8)


def shell_walls(k, w, d, z0, z1, layer, chipped=None):
	fs = box(w, d)
	for i, (f, l) in enumerate(zip(fs, (w, d, w, d))):
		if chipped:
			k.wall(f, 0.0, l, z0, z1, 0.0, layer, left=f"{chipped}{(i - 1) % 4}", right=f"{chipped}{i}")
			k.jamb(f, l, z0, z1, 0.0, -0.05, layer, 1, f"{chipped}{i}")
		else:
			k.sheet(f, [[(0, 0, z0), (l, 0, z0)], [(0, 0, z1), (l, 0, z1)]], layer, 0.8, shift=(rnd(w, i), 0))
	return fs


def motor(k):
	fs = shell_walls(k, 2.5, 2.5, 0.0, 1.50, COMMON, "motor")
	lid(k, 2.5, 2.5, 1.48, 1.60, CAST, 0.03)
	louvre(k, fs[0], 0.55, 1.95, 0.45, 1.25, 0.025)
	louvre(k, fs[2], 0.40, 1.10, 0.55, 1.25, 0.025)
	k.block(fs[1], 0.72, 1.62, -0.02, 0.012, 0.05, 1.36, METAL, density=0.8, v0=0.17)
	for z in (0.3, 1.1): k.block(fs[1], 0.70, 0.84, 0.0, 0.03, z, z + 0.05, RUST, density=0.3)
	k.tube([fs[3].at(0.4, 0.03, 0.0), fs[3].at(0.4, 0.03, 0.9), fs[3].at(0.9, 0.03, 1.0), fs[3].at(0.9, 0.03, 1.45)], 0.025, 6, METAL, 0.27)


def rooflight(k):
	fs = shell_walls(k, 3.0, 3.0, 0.0, 0.40, CAST)
	for i, f in enumerate(fs):
		k.sheet(f, [[(0, 0, 0.40), (3, 0, 0.40)], [(0.12, -0.12, 0.43), (2.88, -0.12, 0.43)]], CAST, 0.6, out=UP + f.n)
		k.window(f, 0.06, 2.94, 0.42, 1.10, -0.05, 6, 2, f"rl{i}", broken=0.2, gone=0.1)
		k.interior(f, 0.06, 2.94, 0.42, 1.10, -0.35, 0.4)
		k.bar(f.at(0.02, 0.0, 0.40), f.at(0.02, 0.0, 1.12), 0.07, 0.05, f.n, METAL, 0.27)
		k.bar(f.at(2.98, 0.0, 0.40), f.at(2.98, 0.0, 1.12), 0.07, 0.05, f.n, METAL, 0.27)
	lid(k, 3.0, 3.0, 1.10, 1.20, METAL, 0.01)
	for i in range(1, 4): # standing seams
		k.bar(np.array([-1.5 + i * 0.75, -1.5, 1.205]), np.array([-1.5 + i * 0.75, 1.5, 1.205]), 0.03, 0.02, UP, METAL, 0.27)


def chimney(k):
	fs = shell_walls(k, 4.0, 1.0, 0.0, 1.66, BRICK, "chim")
	for f, l in zip(fs, (4.0, 1.0, 4.0, 1.0)): # oversailing courses
		for i in range(2):
			o, z = 0.014 * (i + 1), course(1.44) + i * CH
			k.sheet(f, [[(-o, 0, z), (l + o, 0, z)], [(-o, o, z), (l + o, o, z)], [(-o, o, z + CH), (l + o, o, z + CH)]], BRICK, 0.7, out=f.n - UP)
	lid(k, 4.0, 1.0, 1.62, 1.80, CAST, 0.04)
	for i in range(4): # flue mouths
		x = -1.5 + i * 1.0
		k.tube([(x, 0, 1.79), (x, 0, 1.86)], 0.17, 12, RUST if i != 2 else CAST, 0.3)
		k.sheet(Face("loose", (x - 0.12, -0.12, 0), (1, 0, 0), (0, 0, 1)), [[(0, 1.862, 0), (0.24, 1.862, 0)], [(0, 1.862, 0.001), (0.24, 1.862, 0.001)]], INTERIOR, 0.3)
	k.sheet(fs[0], [[(0, 0.01, 0.0), (4, 0.01, 0.0)], [(0, 0.002, 0.20), (4, 0.002, 0.20)]], SCREED, 0.5)
	k.sheet(fs[2], [[(0, 0.01, 0.0), (4, 0.01, 0.0)], [(0, 0.002, 0.20), (4, 0.002, 0.20)]], SCREED, 0.5)


def duct(k):
	fs = box(6.0, 0.8)
	for f, l in zip(fs, (6.0, 0.8, 6.0, 0.8)):
		n = 6 if l > 1 else 1
		for i in range(n):
			a, b = l * i / n, l * (i + 1) / n
			m = 0.012 * (rnd("duct", i, l) - 0.3)
			k.tint = 0.86 + 0.25 * rnd("ductt", i, l)
			k.sheet(f, [[(a, 0, 0.16), ((a + b) / 2, 0, 0.16), (b, 0, 0.16)], [(a, 0, 0.62), ((a + b) / 2, m, 0.62), (b, 0, 0.62)], [(a, 0, 1.08), ((a + b) / 2, 0, 1.08), (b, 0, 1.08)]], METAL, 0.8, shift=(rnd(i, l), 0.27), smooth=True)
			k.tint = 1.0
			if i:
				k.bar(f.at(a, 0.018, 0.14), f.at(a, 0.018, 1.10), 0.05, 0.03, f.n, RUST if rnd("fl", i) < 0.3 else METAL, 0.27)
		k.block(f, 0.0, l, -0.05, 0.0, 0.14, 0.17, METAL, density=0.3, caps=False)
	lid(k, 6.0, 0.8, 1.06, 1.10, METAL, 0.005)
	for i in range(1, 6): k.bar(np.array([-3 + i, -0.4, 1.108]), np.array([-3 + i, 0.4, 1.108]), 0.05, 0.02, UP, METAL, 0.27)
	for x in (-2.5, -0.9, 0.9, 2.5): # sleepers
		b = Face("loose", (x - 0.1, -0.38, 0), (1, 0, 0), (0, -1, 0))
		k.block(b, 0.0, 0.2, -0.76, 0.0, 0.0, 0.15, CAST, density=0.5)
	k.sheet(fs[0], [[(0, -0.30, 0.0), (6, -0.30, 0.0)], [(0, -0.30, 0.16), (6, -0.30, 0.16)]], INTERIOR, 0.3)
	k.sheet(fs[2], [[(0, -0.30, 0.0), (6, -0.30, 0.0)], [(0, -0.30, 0.16), (6, -0.30, 0.16)]], INTERIOR, 0.3)


def tank(k, h, key):
	fs = box(2.0, 2.0)
	for i, f in enumerate(fs):
		k.sheet(f, [[(0, 0, 0.10), (2, 0, 0.10)], [(0, 0, h - 0.03), (2, 0, h - 0.03)]], METAL if h > 1.5 else RUST, 0.8, shift=(rnd(key, i), 0.27 if h > 1.5 else 0))
		k.block(f, 0.02, 1.98, -0.3, -0.03, 0.0, 0.10, CAST, density=0.4)
		for z in ([0.10, h - 0.08] if h < 1.5 else [0.10, 0.70, 1.31, h - 0.08]): k.bar(f.at(0, 0.014, z + 0.03), f.at(2, 0.014, z + 0.03), 0.055, 0.028, f.n, RUST, 0.3)
		for u in (0.03, 0.68, 1.33, 1.97): k.bar(f.at(u, 0.012, 0.10), f.at(u, 0.012, h - 0.03), 0.05, 0.024, f.n, RUST if h > 1.5 else METAL, 0.3)
		for j in range(8):
			k.stud(f, 0.14 + j * 0.246, 0.028, h - 0.05, 0.012, 0.008, 5)
	lid(k, 2.0, 2.0, h - 0.04, h, METAL if h > 1.5 else RUST, 0.02)
	k.block(Face("loose", (0.1, 0.0, h), (1, 0, 0), (0, -1, 0)), 0.0, 0.6, 0.0, 0.6, 0.0, 0.035, RUST, density=0.5) # manhole
	k.tube([fs[1].at(1.6, 0.04, 0.0), fs[1].at(1.6, 0.04, 0.32), fs[1].at(1.6, -0.02, 0.36)], 0.035, 7, METAL, 0.27)


def housing(k):
	fs = shell_walls(k, 2.5, 2.5, 0.0, 0.22, CAST)
	for i, f in enumerate(fs):
		louvre(k, f, 0.06, 1.23, 0.24, 1.14, -0.02, pitch=0.09)
		louvre(k, f, 1.27, 2.44, 0.24, 1.14, -0.02, pitch=0.09)
		k.bar(f.at(0.03, 0.0, 0.22), f.at(0.03, 0.0, 1.18), 0.08, 0.04, f.n, METAL, 0.27)
		k.bar(f.at(2.47, 0.0, 0.22), f.at(2.47, 0.0, 1.18), 0.08, 0.04, f.n, METAL, 0.27)
	lid(k, 2.5, 2.5, 1.17, 1.30, METAL, 0.03)
	for i in range(1, 3): k.bar(np.array([-1.25 + i * 0.833, -1.27, 1.305]), np.array([-1.25 + i * 0.833, 1.27, 1.305]), 0.035, 0.02, UP, RUST, 0.27)


def bunker(k):
	fs = shell_walls(k, 3.0, 0.7, 0.0, 0.90, BRICK, "bunk")
	lid(k, 3.0, 0.7, 0.88, 1.0, CAST, 0.02)
	k.tint = 1.1
	k.sheet(fs[0], [[(1.1, 0.004, 0.0), (1.9, 0.004, 0.0)], [(1.1, 0.004, course(0.62)), (1.9, 0.004, course(0.62))]], COMMON, 0.8)
	k.tint = 1.0


def crates(k):
	for j, (a, b, h) in enumerate(((0.0, 1.02, 0.98), (1.04, 2.02, 1.0), (2.04, 3.0, 0.97))):
		w = b - a
		for i, (f, l) in enumerate(zip(box(w, 0.69), (w, 0.69, w, 0.69))):
			g = Face("loose", f.o + np.array([a + w / 2 - 1.5, 0, 0]), f.r, f.n)
			k.tint = 0.9 + 0.35 * rnd("crate", j, i)
			k.sheet(g, [[(0, -0.02, 0.0), (l, -0.02, 0.0)], [(0, -0.02, h), (l, -0.02, h)]], TIMBER, 0.8, shift=(rnd(j, i), rnd(j, i, "v")))
			for z in (0.0, h - 0.10): k.block(g, 0.0, l, -0.02, 0.0, z, z + 0.10, TIMBER, density=0.6, shift=rnd(j, i, z))
			k.upright = True
			for u in (0.0, l - 0.10): k.block(g, u, u + 0.10, -0.02, 0.0, 0.10, h - 0.10, TIMBER, density=0.6, shift=rnd(j, i, u))
			k.upright = False
			if l > 0.8: k.bar(g.at(0.1, -0.008, 0.1), g.at(l - 0.1, -0.008, h - 0.1), 0.09, 0.02, g.n, TIMBER, 0.3)
		top = Face("loose", (a - 1.5, -0.345, 0), (1, 0, 0), (0, 0, 1))
		for q in range(5): # lid boards
			y = 0.69 * q / 5
			k.tint = 0.95 + 0.4 * rnd("lid", j, q)
			row = int(rnd("lr", j, q) * 14)
			k.patch([[(a - 1.5, y - 0.345, h), (b - 1.5, y - 0.345, h)], [(a - 1.5, y - 0.345 + 0.132, h), (b - 1.5, y - 0.345 + 0.132, h)]], [[(0.1, (row + 0.97) * BOARD), (0.6, (row + 0.97) * BOARD)], [(0.1, (row + 0.05) * BOARD), (0.6, (row + 0.05) * BOARD)]], TIMBER, UP, density=0.8)
		k.tint = 1.0


def blocks(k):
	"""Cast kerb stones stacked in two courses."""
	for r, cuts in enumerate(([0.0, 0.98, 2.02, 3.0], [0.0, 1.45, 3.0])):
		for i, (a, b) in enumerate(zip(cuts, cuts[1:])):
			s = 0.03 * (rnd("blk", r, i) - 0.5)
			f = Face("loose", (-1.5, -0.34 + s, 0), (1, 0, 0), (0, -1, 0))
			k.tint = 0.82 + 0.3 * rnd("bt", r, i)
			z0, z1 = r * 0.5 + 0.004, r * 0.5 + 0.495
			c = 0.02
			k.extrude(f, [(-0.68, z0), (-c, z0), (0, z0 + c), (0, z1 - c), (-c, z1), (-0.68 + c, z1), (-0.68, z1 - c), (-0.68, z0)], np.linspace(a + 0.006, b - 0.006, 4), CAST, wobble=0.008, key=f"b{r}{i}")
	k.tint = 1.0


def skip(k):
	fs = box(3.0, 0.7)
	for i, (f, l) in enumerate(zip(fs, (3.0, 0.7, 3.0, 0.7))):
		k.sheet(f, [[(0.02, -0.04, 0.06), (l - 0.02, -0.04, 0.06)], [(0, -0.02, 0.95), (l, -0.02, 0.95)]], RUST, 0.9, shift=(rnd("sk", i), 0))
		k.block(f, 0.0, l, -0.05, 0.012, 0.93, 1.0, RUST, density=0.5, bevel=0.006)
		k.block(f, 0.0, l, -0.08, 0.0, 0.0, 0.08, RUST, density=0.4)
		for j in range(1, 5 if l > 1 else 2): k.bar(f.at(l * j / (5 if l > 1 else 2), 0.004, 0.06), f.at(l * j / (5 if l > 1 else 2), 0.004, 0.94), 0.06, 0.03, f.n, RUST, 0.3)
	us, vs = np.linspace(-1.46, 1.46, 16), np.linspace(-0.31, 0.31, 6)
	heap = [[(u, v, 0.94 + 0.07 * value_noise(u * 5, v * 5, 21) * (1 if abs(u) < 1.4 and abs(v) < 0.3 else 0.3)) for u in us] for v in vs]
	k.patch(heap, [[(u / 1.6, -v / 1.6) for u in us] for v in vs], DEBRIS, UP, smooth=True)
	for i in range(9): fallen_brick(k, np.array([-1.3 + 2.6 * rnd("sb", i), -0.2 + 0.4 * rnd("sv", i), 0.965]), f"sk{i}")


def cabinet(k):
	fs = shell_walls(k, 3.0, 0.7, 0.0, 0.16, CAST)
	for f, l in ((fs[1], 0.7), (fs[3], 0.7)):
		k.sheet(f, [[(0, -0.02, 0.16), (l, -0.02, 0.16)], [(0, -0.02, 2.13), (l, -0.02, 2.13)]], METAL, 0.8, shift=(rnd(l, f.n[0]), 0.27))
		louvre(k, f, 0.15, 0.55, 1.5, 1.9, 0.0)
	k.sheet(fs[2], [[(0, 0, 0.16), (3, 0, 0.16)], [(0, 0, 2.13), (3, 0, 2.13)]], METAL, 0.5, shift=(0, 0.27))
	for i in range(3):
		louvre_doors(k, Face("loose", fs[0].o + np.array([i, 0, 0.0]), fs[0].r, fs[0].n), 0.02, 0.98, 0.16, 2.12, -0.035, f"cab{i}", leaves=1)
	lid(k, 3.0, 0.7, 2.12, 2.20, METAL, 0.02)


# --- later additions, wall plane at y = 0 ----------------------------------------------------------------

WALL = lambda: Face("loose", (0, 0, 0), (1, 0, 0), (0, -1, 0))


def tin(k):
	cladding(k, WALL(), -1.05, 1.05, 0.0, 1.55, -0.02, 77, sheet_h=1.7)
	k.bar(WALL().at(-1.0, 0.0, 0.8), WALL().at(1.0, 0.0, 0.83), 0.06, 0.03, WALL().n, TIMBER, 0.3)


def sign(k):
	f = WALL()
	k.tint = 1.35
	for i in range(3): k.block(f, -1.6, 1.6, 0.0, 0.03 + 0.004 * i, 0.22 * i, 0.22 * i + 0.214, TIMBER, density=0.8, shift=rnd("sign", i), bevel=0.004)
	k.tint = 1.0
	for a, b in (((-1.62, 0), (1.62, 0)), ((-1.62, 0.66), (1.62, 0.66))): k.bar(f.at(a[0], 0.045, a[1]), f.at(b[0], 0.045, b[1]), 0.045, 0.03, f.n, TIMBER, 0.3)
	for u in (-1.2, 1.2):
		k.bar(f.at(u, 0.06, -0.10), f.at(u, 0.06, 0.78), 0.04, 0.012, f.n, RUST, 0.3)
		k.block(f, u - 0.03, u + 0.03, -0.12, 0.05, 0.70, 0.76, RUST, density=0.3)


def conduit(k):
	f = WALL()
	k.block(f, -0.22, 0.22, -0.12, 0.10, 0.0, 0.62, METAL, v0=0.17, density=0.9, bevel=0.012)
	k.block(f, 0.10, 0.13, 0.10, 0.118, 0.25, 0.38, RUST, density=0.3)
	for i, u in enumerate((-0.13, 0.0, 0.13)):
		top = 1.7 + 0.5 * i
		k.tube([f.at(u, 0.02, 0.60), f.at(u, 0.02, top - 0.1), f.at(u + 0.1, 0.02, top), f.at(1.9, 0.02, top)], 0.018, 6, METAL if i else RUST, 0.27)
		for x in (0.6, 1.4): k.block(f, x, x + 0.03, -0.12, 0.04, top - 0.03, top + 0.03, RUST, density=0.3)


def flue(k):
	f = WALL()
	k.block(f, -0.2, 0.2, -0.12, 0.03, -0.2, 0.2, RUST, density=0.5, bevel=0.01)
	k.tube([f.at(0, -0.10, 0.0), f.at(0, 0.05, 0.02), f.at(0, 0.055, 0.2), f.at(0, 0.055, 4.4)], 0.085, 9, RUST, 0.3)
	for z in (1.0, 2.4, 3.7): k.block(f, -0.12, 0.12, -0.12, 0.06, z, z + 0.05, METAL, density=0.3)


def hoarding(k):
	boards(k, WALL(), -1.1, 1.1, 0.0, 1.3, 0.03, "hoard", lost=())
	for u in (-0.9, 0.0, 0.9):
		k.upright = True
		k.block(WALL(), u, u + 0.09, -0.12, 0.012, -0.05, 1.32, TIMBER, density=0.4)
		k.upright = False


BUILD = [("motor", motor, 2.5, 2.5), ("rooflight", rooflight, 3.0, 3.0), ("chimney", chimney, 4.0, 1.0), ("duct", duct, 6.0, 0.8), ("tank", lambda k: tank(k, 1.0, "t1"), 2.0, 2.0), ("cistern", lambda k: tank(k, 2.0, "t2"), 2.0, 2.0),
	("housing", housing, 2.5, 2.5), ("bunker", bunker, 3.0, 0.7), ("crates", crates, 3.0, 0.7), ("blocks", blocks, 3.0, 0.7), ("skip", skip, 3.0, 0.7), ("cabinet", cabinet, 3.0, 0.7),
	("tin", tin, 0, 0), ("sign", sign, 0, 0), ("conduit", conduit, 0, 0), ("flue", flue, 0, 0), ("hoarding", hoarding, 0, 0)]
PARTS = [(b[0], ((i % 5) * 9.0 - 18.0, (i // 5) * 7.0 - 10.0, 0.0 if b[2] else 1.2)) for i, b in enumerate(BUILD)]


def build(tessellate):
	k = start(H, 9)
	k.tag = "loose"
	for i, b in enumerate(BUILD):
		k.part = i
		b[1](k)
	return k


def stage(stand_in):
	stand_in((90, 90, 0.2), (0, 0, -0.1), (0.17, 0.16, 0.15))
	for (name, at), b in zip(PARTS, BUILD):
		if not b[2]: stand_in((5.0, 0.4, 7.0), (at[0], at[1] + 0.325, 3.5), (0.26, 0.22, 0.19))
