"""The works building: 8 x 8 m, 9 m high, front to the south. Nothing passes 0.15 m outside the collision box."""
from parts import *

H = 9.0
BAY = -0.115 # half a brick behind the piers


def front(k):
	f = FACES["front"]
	k.tag = "front"
	L = BRICK
	base, top = course(0.62), course(8.17)
	bays = [(0.62, 2.30), (2.84, 5.00), (5.46, 7.38)]
	# Piers with chipped arrises, their returns, and the outer corners.
	edges = [0.0] + [u for b in bays for u in b] + [8.0]
	for i in range(0, 8, 2):
		a, b = edges[i], edges[i + 1]
		k.wall(f, a, b, base, top, 0.0, L, left="cornerSW" if i == 0 else f"p{a}", right="cornerSE" if i == 6 else f"p{b}")
	for a, b in bays:
		k.jamb(f, a, base, top, 0.0, BAY, L, 1, f"p{a}")
		k.jamb(f, b, base, top, 0.0, BAY, L, -1, f"p{b}")
	# Plinth: dressed concrete with a weathered top, cut by the two doors.
	door, cart = (0.98, 1.98), (2.94, 4.90)
	cartz = course(2.55)
	cuts = [(0.0, door[0]), (door[1], cart[0]), (cart[1], 8.0)]
	for a, b in cuts:
		n = max(1, int((b - a) / 0.45))
		k.extrude(f, [(BAY, 0.0), (0.035, 0.0), (0.035, base - 0.05), (0.028, base - 0.036), (0.0, base + 0.004), (BAY - 0.002, base + 0.03)],
			[a + (b - a) * i / n for i in range(n + 1)], CONCRETE, v0=0.745, wobble=0.010, key="plinth", shift=0.0)
	for a in (1.98 + 0.35, 2.6, 5.4, 6.9): # block joints
		k.bar(f.at(a, 0.0355, 0.0), f.at(a, 0.0355, base - 0.05), 0.009, 0.004, f.n, METAL, 0.72)

	# --- hoist bay: works door, then two loading doors above each other
	a, b = bays[0]
	doorz = course(2.33)
	h0 = opening(k, f, *door, 0.0, doorz, BAY, L, inner=False)
	h1 = opening(k, f, 0.84, 2.08, course(3.30), course(5.38), BAY, L, rise=0.14)
	h2 = opening(k, f, 0.84, 2.08, course(6.30), course(7.86) - 0.02, BAY, L, rise=0.12)
	k.wall(f, a, b, base, top, BAY, L, holes=[(door[0], door[1], base, doorz), h1, h2])
	k.extrude(f, [(BAY, doorz), (BAY + 0.03, doorz), (BAY + 0.03, doorz + 0.21), (BAY, doorz + 0.21)], np.linspace(0.80, 2.16, 5), CONCRETE, v0=0.46, wobble=0.006, key="ld")
	steel_door(k, f, door[0], door[1], 0.0, doorz, -0.30)
	timber_doors(k, f, 0.84, 2.08, h1[2], course(5.38), -0.235, "l1")
	timber_doors(k, f, 0.84, 2.08, h2[2], course(7.86) - 0.02, -0.235, "l2", ajar=1)
	for h in (h1, h2): # steel channel threshold, bolted
		k.block(f, 0.76, 2.16, BAY - 0.12, 0.02, h[2] - 0.13, h[2] + 0.012, RUST, density=0.8, bevel=0.006)
		stain(f, 0.76, 2.16, h[2] - 0.12, 0.7, 0.75, "rust")
	for s in (0.90, 2.02): # landing brackets
		k.block(f, s - 0.03, s + 0.03, BAY, -0.01, h1[2] - 0.42, h1[2] - 0.13, RUST, density=0.4)

	# --- cart bay: widened later for a steel shutter
	a, b = bays[1]
	hc = opening(k, f, *cart, 0.0, cartz, BAY, L)
	lint = course(cartz + 0.30)
	w1 = opening(k, f, 3.06, 4.78, course(3.86), course(5.62), BAY, L, rise=0.21)
	w2 = opening(k, f, 3.06, 4.78, course(6.50), course(7.80), BAY, L, rise=0.19)
	k.wall(f, a, b, base, top, BAY, L, holes=[(cart[0], cart[1], base, cartz), (a, b, cartz, lint), w1, w2])
	k.extrude(f, [(BAY - .1, cartz), (-0.045, cartz), (-0.035, cartz + 0.01), (-0.035, lint - 0.01), (-0.045, lint), (BAY - .1, lint)],
		np.linspace(a, b, 8), CONCRETE, v0=0.335, wobble=0.008, key="cart", caps=False)
	k.shutter(f, cart[0] + 0.05, cart[1] - 0.05, 0.16, cartz, -0.30, "sh")
	for u, s in ((cart[0], 1), (cart[1], -1)): # guides and scraped steel guards on the jambs
		k.block(f, min(u, u + s * 0.08), max(u, u + s * 0.08), -0.36, -0.235, 0.0, cartz, METAL, v0=0.27, density=0.5)
		k.bar(f.at(u - s * 0.03, BAY + 0.012, 0.0), f.at(u - s * 0.03, BAY + 0.012, 1.45), 0.075, 0.01, f.n, RUST, 0.55, density=0.6)
	k.window(f, 3.06, 4.78, w1[2], course(5.62), -0.235, 6, 5, "w1", vent=(1, 2, 4, 4), tilt=-0.30)
	k.window(f, 3.06, 4.78, w2[2], course(7.80), -0.235, 6, 4, "w2", gone=0.10, broken=0.20)
	sill(k, f, 3.06, 4.78, -0.25, BAY + 0.085, w1[2])
	sill(k, f, 3.06, 4.78, -0.25, BAY + 0.085, w2[2])

	# --- window bay: ground floor boarded, first floor bricked up, top still glazed
	a, b = bays[2]
	g = opening(k, f, 5.66, 7.18, course(1.24), course(2.62), BAY, L, rise=0.17)
	w3 = opening(k, f, 5.66, 7.18, course(3.86), course(5.62), BAY, L, rise=0.18, inner=False)
	w4 = opening(k, f, 5.66, 7.18, course(6.50), course(7.80), BAY, L, rise=0.17)
	k.wall(f, a, b, base, top, BAY, L, holes=[g, w3, w4])
	k.window(f, 5.66, 7.18, g[2], course(2.62), -0.27, 5, 4, "g", gone=0.3, broken=0.3)
	z = g[2] + 0.02
	i = 0
	while z < 2.36: # boards nailed across, one lost, one slipped
		if i != 3:
			t = 0.022 * (rnd("board", i) - 0.5) + (0.10 if i == 5 else 0.0)
			hgt = 0.155 + 0.03 * rnd("bh", i)
			l0, l1 = 5.68 + 0.05 * rnd("l", i), 7.16 - 0.06 * rnd("r", i)
			q = [(-0.02 * rnd("c", i, n) - 0.175) for n in range(4)]
			dz = (l1 - l0) * t
			pts = [[(l0, q[0], z), (l1, q[1], z + dz)], [(l0, q[2], z + hgt), (l1, q[3], z + dz + hgt)]]
			k.tint = 1.1 + 0.5 * rnd("tone", i)
			row, su = int(rnd("row", i) * 14), rnd(i, "s")
			k.patch(f.grid(pts), [[(su, (row + 0.97) * BOARD), (su + 0.95, (row + 0.97) * BOARD)], [(su, (row + 0.05) * BOARD), (su + 0.95, (row + 0.05) * BOARD)]], TIMBER, f.n, density=0.9)
			for s in (l0 + 0.06, l1 - 0.06):
				k.stud(f, s, max(q) + 0.004, z + hgt * 0.5 + (dz if s > 6 else 0), 0.009, 0.004, 5)
			k.sheet(f, [[(l0, q[2], z + hgt), (l1, q[3], z + dz + hgt)], [(l0, q[2] - 0.025, z + hgt), (l1, q[3] - 0.025, z + dz + hgt)]], TIMBER, out=UP, density=0.4)
			k.tint = 1.0
		z += 0.185
		i += 1
	k.tint = 1.12 # newer, paler brick set back from the wall
	k.wall(f, 5.66, 7.18, w3[2], course(5.62), BAY - 0.075, COMMON, holes=[(6.22, 6.62, course(4.98), course(5.28))])
	k.tint = 1.0
	vent(k, f, 6.22, 6.62, course(4.98), course(5.28), BAY - 0.075)
	k.window(f, 5.66, 7.18, w4[2], course(7.80), -0.235, 5, 4, "w4", vent=(1, 1, 3, 3), tilt=0.0)
	for h in (g, w3, w4):
		sill(k, f, 5.66, 7.18, -0.25, BAY + 0.085, h[2])

	# Corbelled head of each bay, frieze, dentils, cornice, parapet, coping.
	for a, b in bays:
		for i in range(3):
			d = BAY + (i + 1) * 0.029
			k.sheet(f, [[(a, BAY - 0.0, top + i * CH), (b, BAY, top + i * CH)], [(a, d, top + i * CH), (b, d, top + i * CH)],
				[(a, d, top + (i + 1) * CH), (b, d, top + (i + 1) * CH)]], L, out=f.n * 1.0 - UP * 1.0)
	up = top + 3 * CH
	for a, b in bays: # pier sides beside the corbels
		for u, s in ((a, 1), (b, -1)):
			k.sheet(f, [[(u, 0.0, top), (u, BAY, top)], [(u, 0.0, up), (u, BAY, up)]], L, out=f.r * s, density=0.6)
	for a, b in zip(edges[0::2], edges[1::2]):
		k.wall(f, a, b, top, up, 0.0, L)
	eave = course(8.62)
	k.wall(f, 0.0, 8.0, up, eave + 0.16, 0.0, L, left="cornerSW", right="cornerSE")
	k.dentils(f, 0.02, 7.98, eave, 0.0, 0.052, L)
	zc = eave + 2 * CH
	k.extrude(f, [(0.0, zc), (0.066, zc), (0.074, zc + 0.03), (0.105, zc + 0.045), (0.140, zc + 0.062), (0.143, zc + 0.115), (0.128, zc + 0.13), (-0.10, zc + 0.165)],
		np.linspace(0.0, 8.0, 27), CONCRETE, v0=0.335, wobble=0.013, key="cornice")
	stain(f, 0.0, 8.0, zc, 0.62, 0.7)
	stain(f, 5.05, 5.40, zc, 2.6, 0.8, "lime")
	parapet = zc + 0.15
	return parapet


def side(k, tessellate):
	"""Shade side: common brick, few openings, render, tin patch, ladder, pipe."""
	f = FACES["side"]
	k.tag = "side"
	q = 0.62 # the good brick returns one pier's width round the corner
	k.jamb(FACES["front"], 8.0, 0.0, course(8.62) + 0.16, 0.0, -0.05, BRICK, 1, "cornerSE")
	k.wall(f, 0.05, q, 0.0, H, 0.0, BRICK)
	k.sheet(f, [[(q, 0.0, 0.0), (q, 0.0, H)], [(q, SIDE, 0.0), (q, SIDE, H)]], BRICK, out=f.r, density=0.5)
	a = lintel_window(k, f, 1.55, 2.55, course(3.95), course(5.25), SIDE, 3, 4, "s1", broken=0.2)
	b = lintel_window(k, f, 1.55, 2.55, course(6.75), course(7.75), SIDE, 3, 3, "s2", gone=0.2)
	c = lintel_window(k, f, 5.35, 6.35, course(3.95), course(5.25), SIDE, 3, 4, "s3", vent=(0, 1, 3, 3), tilt=-0.42)
	# Cart door bricked up long ago; its arch still shows.
	g = opening(k, f, 4.75, 6.75, 0.0, course(2.62), SIDE, COMMON, rise=0.30, inner=False)
	k.tint = 1.10
	k.wall(f, 4.75, 6.75, 0.0, course(2.62), SIDE - 0.06, BRICK)
	k.tint = 1.0
	k.wall(f, q, 8.0, 0.0, H, SIDE, COMMON, holes=[a, b, c, g], right="cornerNE")
	k.coat(f, 0.78, 4.70, 0.0, 3.66, SIDE, 0.028, 41, tessellate, level=0.12, flush="r", hurt=[(1.0, 1.1, 0.45, 1.2), (3.6, 3.5, 0.3, 0.8)])
	# Tin over a failed stretch of wall: battens, then lapped sheets, lower row first.
	for z in (5.78, 6.75, 7.72, 8.5):
		k.block(f, 4.30, 7.62, SIDE, SIDE + 0.035, z, z + 0.05, TIMBER, density=0.4)
	for row, z0, hgt in ((0, 5.62, 1.55), (1, 7.02, 1.62)):
		for i in range(4):
			if row == 0 and i == 1:
				continue # blown off
			slip = -0.16 if (row, i) == (0, 2) else 0.0
			k.corrugated(f, 4.32 + i * 7 * WAVE, z0 + 0.03 * rnd(row, i) + slip, 8, hgt, SIDE + 0.050 + 0.007 * (i % 2) + 0.015 * row, 7 + row * 4 + i,
				lift=0.045 if row == 0 else 0.03, turn=0.012 * (rnd(row, i, "t") - 0.5) + (0.03 if slip else 0.0))
	stain(f, 4.3, 7.4, 5.62, 1.5, 0.8, "rust")
	pipe(k, f, 0.70, 0.35, 8.55, hopper=True)
	ladder(k, f, 3.20, 2.45, 9.75, H)
	for u in (1.05, 4.05, 7.3):
		tie_plate(k, f, u, 6.02, SIDE)
	# Supply cable: along the wall, down to a fuse box by the old cart door.
	cable(k, f, [(0.95, 5.62, SIDE), (2.95, 5.60, SIDE)])
	cable(k, f, [(2.95, 5.60, SIDE), (2.95, 3.72, SIDE + 0.029), (4.35, 3.68, SIDE + 0.029), (4.35, 2.10, SIDE + 0.029)])
	fuse_box(k, f, 4.35, 1.62, SIDE)


def plain(k, tessellate):
	"""Rear and the side towards the yard: cheap brick, but every change of use has left its mark."""
	f = FACES["rear"]
	k.tag = "rear"
	holes = [lintel_window(k, f, 1.25, 2.60, course(6.62), course(7.78), SIDE, 4, 3, "r2", vent=(1, 0, 3, 2), tilt=-0.35),
		lintel_window(k, f, 5.75, 6.75, course(6.75), course(7.75), SIDE, 3, 3, "r3", gone=0.25),
		lintel_window(k, f, 5.75, 6.75, course(4.75), course(5.95), SIDE, 3, 4, "r1")]
	holes.append(blocked(k, f, 1.25, 2.60, course(3.95), course(5.35), SIDE, "rb", BRICK, rise=0.16))
	sill(k, f, 1.25, 2.60, -0.1, SIDE + 0.05, course(3.95))
	# A shed once leaned here: its whitewashed inside wall, the flashing line and the joist holes are left.
	a, b = f.at(2.95, SIDE + 0.012, 3.42), f.at(7.78, SIDE + 0.012, 2.72)
	k.bar(a, b, 0.09, 0.02, f.n, SCREED, 0.3)
	SHELL["paint"].append(("rear", 2.98, 7.74, 0.0, 3.36, 2.68, 1.0))
	stain(f, 3.0, 7.7, 2.9, 0.8, 0.5)
	for i in range(6):
		u = 3.35 + i * 0.78
		z = course(3.0 - (u - 2.95) * 0.145)
		holes.append((u, u + 0.115, z, z + 2 * CH))
		k.sheet(f, [[(u, SIDE - 0.09, z), (u + 0.115, SIDE - 0.09, z)], [(u, SIDE - 0.09, z + 2 * CH), (u + 0.115, SIDE - 0.09, z + 2 * CH)]], INTERIOR, density=0.3)
		returns(k, f, u, u + 0.115, z, z + 2 * CH, SIDE, SIDE - 0.09, COMMON, density=0.3)
	g = opening(k, f, 3.1, 4.4, 0.0, course(2.4), SIDE, COMMON, inner=False)
	head(k, f, 3.1, 4.4, g[3], SIDE)
	timber_doors(k, f, 3.1, 4.4, 0.0, g[3], -0.2, "rd")
	k.wall(f, 0.0, 8.0, 0.0, H, SIDE, COMMON, holes=holes + [g], left="cornerNE", right="cornerNW")
	k.jamb(f, 0.0, 0.0, H, SIDE, SIDE - 0.02, COMMON, -1, "cornerNE")
	pipe(k, f, 7.4, 0.3, 8.55, hopper=True)
	# Flue of the forge that stood in the shed; its soot marks the wall.
	k.tube([f.at(4.86, 0.02, 3.55), f.at(4.86, 0.045, 3.75), f.at(4.86, 0.045, 8.9), f.at(4.86, 0.045, 9.55)], 0.09, 9, RUST, 0.3)
	for z in (4.4, 6.2, 8.0):
		k.block(f, 4.74, 4.98, SIDE, 0.05, z, z + 0.05, RUST, density=0.3)
		stain(f, 4.76, 4.96, z, 1.0, 0.8, "rust")
	for u in (0.6, 4.0):
		tie_plate(k, f, u, 6.02, SIDE)
	cable(k, f, [(6.95, 6.35, SIDE), (6.95, 3.2, SIDE), (7.15, 3.1, SIDE)])
	f = FACES["west"]
	k.tag = "west"
	k.jamb(FACES["rear"], 8.0, 0.0, H, SIDE, SIDE - 0.02, COMMON, 1, "cornerNW")
	k.coarse = False
	k.jamb(FACES["front"], 0.0, 0.0, course(8.62) + 0.16, 0.0, -0.05, BRICK, -1, "cornerSW")
	k.coarse = True
	a = lintel_window(k, f, 2.0, 3.0, course(6.75), course(7.75), SIDE, 3, 3, "e1")
	b = opening(k, f, 4.7, 5.9, course(3.95), course(5.25), SIDE, COMMON, inner=False)
	k.tint = 1.1
	k.wall(f, 4.7, 5.9, b[2], b[3], SIDE - 0.05, BRICK)
	k.tint = 1.0
	sill(k, f, 4.7, 5.9, -0.1, SIDE + 0.05, b[2])
	k.wall(f, 0.0, 7.38, 0.0, H, SIDE, COMMON, holes=[a, b])
	k.sheet(f, [[(7.38, 0.0, 0.0), (7.38, 0.0, H)], [(7.38, SIDE, 0.0), (7.38, SIDE, H)]], BRICK, out=-f.r, density=0.5)
	k.wall(f, 7.38, 7.95, 0.0, H, 0.0, BRICK)
	pipe(k, f, 7.2, 1.25, 8.6, hopper=True) # broken off; the wall below it is wet
	for u in (1.2, 4.0):
		tie_plate(k, f, u, 6.02, SIDE)


def roof(k, parapet):
	roof_deck(k, H, 11, patches=3)
	coping_h = 0.075
	for name in FACES:
		f = FACES[name]
		k.tag = name
		wall_top = parapet if name == "front" else H + 0.03
		if name == "front":
			step = [(0.0, 0.40, parapet + CH), (0.40, 2.52, parapet + 3 * CH), (2.52, 8.0, parapet + CH)]
			for a, b, z in step:
				k.wall(f, a, b, parapet - 0.05, z, -0.02, BRICK)
				k.wall(f, a, b, H, z, -0.22, BRICK)
				k.charts[-1]["out"] = np.broadcast_to(-f.n, k.charts[-1]["p"].shape)
				if z > parapet + 1.5 * CH:
					for u, s in ((a, -1), (b, 1)):
						k.sheet(f, [[(u, -0.02, parapet), (u, -0.22, parapet)], [(u, -0.02, z), (u, -0.22, z)]], BRICK, out=f.r * s)
		else:
			step = [(0.0, 8.0, wall_top)]
		for a, b, z in step: # coping stones, shifted by frost; one has gone
			n = max(1, int(round((b - a) / 0.92)))
			for i in range(n):
				key = (name, a, i)
				if key in (("front", 2.52, 3), ("side", 0.0, 6)):
					continue
				u0, u1 = a + (b - a) * i / n + 0.004, a + (b - a) * (i + 1) / n - 0.004
				s, r, l = 0.022 * (rnd(*key) - 0.5), 0.02 * (rnd(*key, "r") - 0.5), 0.012 * rnd(*key, "l")
				prof = [(-0.25 + s, z + l), (0.028 + s, z + l), (0.036 + s, z + 0.012 + l), (0.036 + s, z + coping_h - 0.012 + l), (0.024 + s, z + coping_h + l), (-0.11 + s, z + coping_h + 0.02 + l), (-0.25 + s, z + coping_h - 0.005 + l), (-0.25 + s, z + l)]
				k.extrude(f, prof, np.linspace(u0, u1, 4), CONCRETE, v0=0.335, wobble=0.012, key=str(key), density=0.7)
				stain(f, u1 - 0.03, u1 + 0.05, z, 0.7, 0.6)
	# Hoist beam over the loading doors, above the roof line.
	f = FACES["front"]
	k.tag = "front"
	z = parapet + 3 * CH + coping_h + 0.02
	for lo, hi, w in ((z, z + 0.014, 0.11), (z + 0.014, z + 0.186, 0.012), (z + 0.186, z + 0.2, 0.11)):
		k.block(f, 1.46 - w / 2, 1.46 + w / 2, -1.5, 0.92, lo, hi, RUST, density=0.4)
	k.block(f, 1.39, 1.53, 0.55, 0.72, z - 0.13, z + 0.03, RUST, density=0.4, bevel=0.02)
	k.block(f, 1.30, 1.62, -1.45, -1.2, H, z, CONCRETE, v0=0.46, density=0.4)
	k.tag = "roof"
	k.tube([(-2.6, 2.4, H), (-2.6, 2.4, H + 1.3)], 0.085, 8, RUST, 0.3)
	k.tube([(-2.6, 2.4, H + 1.38), (-2.6, 2.4, H + 1.42)], 0.16, 8, RUST, 0.3)


def build(tessellate):
	k = start(H, 0, soot={"front": (8.75, 0.45, 0.62), "side": (8.95, 0.4, 0.45), "rear": (8.95, 0.4, 0.45), "west": (8.95, 0.4, 0.45)},
		bays={"front": (8.2, -0.03)}, wet=[("west", 7.2, 0.35, 0.9), ("front", 5.23, 0.22, 0.75), ("rear", 7.4, 0.25, 0.5)],
		paint=[("front", 0.0, 8.0, 5.85, 6.41, 6.41, 1.0)],
		coats=[dict(face="side", seed=900, patch=(1.43, 2.61, 1.29, 2.41), cracks=((3.2, 2.8, -1.9, 2.0), (3.62, 2.8, -0.6, 0.9), (1.5, 3.3, -1.3, 1.5), (4.3, 1.62, -2.6, 1.1), (3.2, 2.8, 2.6, 0.7)))])
	parapet = front(k)
	pipe(k, FACES["front"], 5.23, 0.72, 8.40, hopper=False)
	cable(k, FACES["front"], [(0.10, 5.80), (0.56, 5.79)])
	cable(k, FACES["front"], [(2.40, 5.77), (2.78, 5.76)])
	k.tag = "front"
	for u in (0.31, 2.57, 7.69):
		tie_plate(k, FACES["front"], u, 6.02)
	side(k, tessellate)
	k.coarse = True
	plain(k, tessellate)
	k.coarse = False
	roof(k, parapet)
	ground(k, [("front", 0.0, 0.96), ("front", 2.0, 2.92), ("front", 4.92, 8.0), ("side", 0.0, 8.0), ("rear", 0.0, 3.08), ("rear", 4.42, 8.0), ("west", 0.0, 8.0)],
		[("front", 5.23, 0.3, 0.9, "wet"), ("front", 7.9, 0.4, 0.6, "brick"), ("side", 0.7, 0.35, 0.8, "wet"), ("side", 1.1, 0.7, 0.8, "render"), ("side", 6.9, 0.5, 0.5, "brick"),
			("rear", 7.4, 0.35, 0.9, "wet"), ("rear", 1.9, 0.6, 0.5, "brick"), ("west", 7.2, 0.6, 1.2, "wet"), ("west", 0.2, 0.5, 0.5, "brick"), ("west", 5.3, 0.7, 0.4, "brick")], 5, slabs=4)
	return k
