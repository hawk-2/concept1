"""Building parts shared by all shells: openings, doors, pipes, copings, frames, roofs and the ground line.
A shell module names its height, fills SHELL while it builds, and leaves its stains and openings here."""
import math

import numpy as np

from facade_kit import *

DEEP = -0.585
SIDE = -0.02
FACES = {
	"front": Face("front", (-4, -4, 0), (1, 0, 0), (0, -1, 0)),
	"side": Face("side", (4, -4, 0), (0, 1, 0), (1, 0, 0)),
	"rear": Face("rear", (4, 4, 0), (-1, 0, 0), (0, 1, 0)),
	"west": Face("west", (-4, 4, 0), (0, -1, 0), (-1, 0, 0)),
}
UP = np.array([0, 0, 1.0])
# Stains: face, u0, u1, z where they start, length, strength, kind (dirt, rust, lime).
STAINS = []
OPENINGS = [] # for the climber's arms: face, u0, u1, z0, z1
# What the weathering needs to know about a shell.
# soot: face -> (z it hangs from, how far it reaches, strength); bays: face -> (head of the recessed bays, depth they start at)
# wet: (face, u, width, how much higher the damp climbs); paint: (face, u0, u1, z0, z1, strength); coat: render coats
SHELL = dict(height=9.0, seed=0, soot={}, bays={}, wet=[], paint=[], coats=[], tone={})


def start(height, seed, **more):
	STAINS.clear()
	OPENINGS.clear()
	SHELL.update(dict(height=height, seed=seed, soot={}, bays={}, wet=[], paint=[], coats=[], tone={}))
	SHELL.update(more)
	return Kit()


def opening(k, f, u0, u1, z0, z1, d, layer, rise=0.0, head=None, room=0.5, inner=True):
	"""Returns of an opening. Gives back the hole to cut from the wall."""
	spring = z1 - rise
	for u, side in ((u0, 1), (u1, -1)):
		k.jamb(f, u, z0, spring, d, DEEP if inner else -0.33, layer, side)
	back = DEEP if inner else -0.33
	k.sheet(f, [[(u0, d, z0), (u1, d, z0)], [(u0, back, z0), (u1, back, z0)]], CONCRETE, out=UP, density=0.5)
	top = z1
	if rise:
		top = course(z1 + 0.29)
		k.arch(f, u0, u1, spring, rise, d, back, layer, top)
	else:
		k.sheet(f, [[(u0, d, z1), (u1, d, z1)], [(u0, back, z1), (u1, back, z1)]], CONCRETE, out=-UP, density=0.5)
	if inner:
		k.interior(f, u0, u1, z0, z1, DEEP, room)
	OPENINGS.append((f.name, u0, u1, z0, z1))
	return (u0, u1, z0, top, spring)


def stain(f, u0, u1, z, length, strength, kind="dirt"):
	STAINS.append((f.name, u0, u1, z, length, strength, kind))


def sill(k, f, u0, u1, d0, d1, z):
	k.sill(f, u0 - 0.09, u1 + 0.09, d0, d1, z)
	stain(f, u0 - 0.09, u0 + 0.12, z - 0.1, 1.15, 0.95)
	stain(f, u1 - 0.12, u1 + 0.09, z - 0.1, 0.95, 0.9)
	stain(f, u0 + 0.1, u1 - 0.1, z - 0.1, 0.45, 0.55)


def timber_doors(k, f, u0, u1, z0, z1, d, seed, ajar=None):
	mid = (u0 + u1) / 2
	k.upright = True
	k.tint = 1.25
	for i, (a, b) in enumerate(((u0 + 0.01, mid - 0.006), (mid + 0.006, u1 - 0.01))):
		if ajar == i: # swung inwards, seen on edge
			hinge = a if i == 0 else b
			s = 1 if i == 0 else -1
			w = b - a
			c, q = math.cos(1.05), math.sin(1.05)
			pts = [[(hinge, d, z0 + 0.03), (hinge + s * w * c, d - w * q * 0.62, z0 + 0.03)], [(hinge, d, z1 - 0.02), (hinge + s * w * c, d - w * q * 0.62, z1 - 0.02)]]
			k.sheet(f, pts, TIMBER, density=0.7)
			continue
		k.block(f, a, b, d - 0.04, d, z0 + 0.025, z1 - 0.015, TIMBER, density=0.8, shift=rnd(seed, i))
		k.upright = False
		for z in (z0 + 0.22, (z0 + z1) / 2, z1 - 0.28): # ledges
			k.block(f, a + 0.03, b - 0.03, d, d + 0.028, z, z + 0.13, TIMBER, density=0.6, shift=rnd(seed, i, z), bevel=0.004)
		k.upright = True
		for z in (z0 + 0.285, z1 - 0.215): # strap hinges
			s = a if i == 0 else b
			e = s + (0.44 if i == 0 else -0.44)
			k.bar(f.at(s, d + 0.036, z), f.at(e, d + 0.036, z), 0.045, 0.007, f.n, RUST, 0.2)
			k.stud(f, s + (0.05 if i == 0 else -0.05), d + 0.036, z, 0.016, 0.008)
			k.stud(f, e, d + 0.036, z, 0.014, 0.008)
			stain(f, min(s, e), max(s, e), z, 0.35, 0.4, "rust")
	k.upright, k.tint = False, 1.0
	k.bar(f.at(mid + 0.09, d + 0.03, (z0 + z1) / 2 - 0.02), f.at(mid + 0.09, d + 0.03, (z0 + z1) / 2 + 0.18), 0.02, 0.03, f.n, RUST, 0.2)


def pipe(k, f, u, z0, z1, r=0.052, hopper=False):
	c = r + 0.012
	k.tube([f.at(u, c, z) for z in np.linspace(z1, z0, 5)], r, 8, METAL, 0.27)
	z = z1 - 0.25
	while z > z0 + 0.1: # socket joints and holderbats
		k.tube([f.at(u, c, z), f.at(u, c, z + 0.09)], r + 0.011, 8, METAL, 0.27)
		k.block(f, u - 0.095, u + 0.095, -0.13, 0.014, z + 0.02, z + 0.07, RUST, density=0.3)
		stain(f, u - 0.1, u + 0.1, z, 0.55, 0.55, "rust")
		z -= 1.83
	if hopper:
		k.extrude(f, [(0.0, z1 - 0.02), (0.03, z1 - 0.02), (0.128, z1 + 0.13), (0.128, z1 + 0.25), (0.115, z1 + 0.25), (0.0, z1 + 0.12)],
			[u - 0.13, u + 0.13], METAL, 0.17)


def cable(k, f, points, sag=0.02, r=0.009, clips=True):
	path = []
	for (a, b) in zip(points, points[1:]):
		n = max(1, int(math.dist(a, b) / 0.7))
		for i in range(n):
			for q in (0.0, 0.5):
				t = (i + q) / n
				u, z = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
				flat = abs(b[0] - a[0]) > abs(b[1] - a[1])
				d = 0.012 + (a[2] if len(a) > 2 else 0.0)
				path.append(f.at(u, d + (0.006 if q else 0), z - (sag * (0.6 + rnd(u, z)) if q and flat else 0)))
				if clips and q == 0.0:
					k.block(f, u - 0.018, u + 0.018, d - 0.012, d + 0.013, z - 0.014, z + 0.014, RUST, density=0.2, caps=False)
	e = points[-1]
	path.append(f.at(e[0], 0.012 + (e[2] if len(e) > 2 else 0), e[1]))
	k.tube(path, r, 4, METAL, 0.27, density=0.25)


def tie_plate(k, f, u, z, d=0.0, r=0.15):
	k.stud(f, u, d, z, r, 0.022, 12, RUST, 0.8)
	k.stud(f, u, d + 0.02, z, 0.034, 0.05, 6, RUST, 0.5)
	stain(f, u - 0.11, u + 0.11, z - r * 0.8, 0.8, 0.75, "rust")


def steel_door(k, f, u0, u1, z0, z1, d):
	"""Sheet steel door from the scanned set, with a blind light above."""
	for u, s in ((u0, 1), (u1, -1)):
		k.block(f, min(u, u + s * 0.055), max(u, u + s * 0.055), d - 0.02, d + 0.05, z0, z1, METAL, v0=0.27, density=0.5, bevel=0.006)
	k.block(f, u0, u1, d - 0.02, d + 0.05, z1 - 0.06, z1, METAL, v0=0.27, density=0.5)
	head = z1 - 0.32
	k.block(f, u0 + 0.05, u1 - 0.05, d - 0.02, d + 0.045, head - 0.05, head, METAL, v0=0.27, density=0.5)
	k.window(f, u0 + 0.05, u1 - 0.05, head, z1 - 0.05, d + 0.02, 3, 1, "over", gone=0.0, broken=0.35)
	k.interior(f, u0, u1, head, z1, d - 0.05)
	a, b, lo, hi = u0 + 0.055, u1 - 0.055, z0 + 0.05, head - 0.05
	k.tint = 0.85
	k.patch(f.grid([[(a, d, lo), (b, d, lo)], [(a, d, hi), (b, d, hi)]]), [[(0.412, 0.995), (0.652, 0.995)], [(0.412, 0.478), (0.652, 0.478)]], DOOR, f.n)
	k.tint = 1.0
	for z in (lo + 0.25, hi - 0.35):
		k.tube([f.at(a + 0.01, d + 0.016, z), f.at(a + 0.01, d + 0.016, z + 0.11)], 0.014, 6, METAL, 0.27)
	k.tube([f.at(b - 0.09, d, 1.05), f.at(b - 0.09, d + 0.055, 1.05), f.at(b - 0.2, d + 0.055, 1.05)], 0.011, 6, RUST, 0.2)
	k.block(f, u0, u1, d - 0.02, 0.03, 0.0, 0.055, CONCRETE, v0=0.46, bevel=0.008)


def vent(k, f, u0, u1, z0, z1, d):
	k.sheet(f, [[(u0, d - 0.07, z0), (u1, d - 0.07, z0)], [(u0, d - 0.07, z1), (u1, d - 0.07, z1)]], INTERIOR, density=0.3, extra=0.0)
	for a, b in (((u0, z0), (u1, z0)), ((u1, z0), (u1, z1)), ((u1, z1), (u0, z1)), ((u0, z1), (u0, z0))):
		k.bar(f.at(a[0], d + 0.012, a[1]), f.at(b[0], d + 0.012, b[1]), 0.035, 0.07, f.n, RUST, 0.3)
	n = 6
	for i in range(n): # sloping blades
		z = z0 + (i + 0.35) * (z1 - z0) / n
		k.sheet(f, [[(u0, d + 0.008, z), (u1, d + 0.008, z)], [(u0, d - 0.04, z + 0.05), (u1, d - 0.04, z + 0.05)]], RUST, density=0.5, out=f.n + UP)
	stain(f, u0, u1, z0, 0.8, 0.8, "rust")


def lintel_window(k, f, u0, u1, z0, z1, d, cols, rows, seed, layer=COMMON, **kw):
	h = opening(k, f, u0, u1, z0, z1, d, layer)
	k.extrude(f, [(d, z1), (d + 0.012, z1), (d + 0.012, z1 + 0.225), (d, z1 + 0.225)], np.linspace(u0 - 0.2, u1 + 0.2, 4), CONCRETE, v0=0.46, wobble=0.005, key=seed)
	k.window(f, u0, u1, z0, z1, d - 0.12, cols, rows, seed, **kw)
	sill(k, f, u0, u1, d - 0.14, d + 0.05, z0)
	return h


class SlopeFace(Face):
	def __init__(self, base, up):
		super().__init__(base.name, base.o, base.r, base.n)
		self.up = up

	def at(self, u, d, z):
		return self.o + self.r * u + self.n * d + self.up * z


# --- edges, frames, claddings -----------------------------------------------------------------

def corner(k, z1, layer=BRICK, d=0.0, faces=("front", "side", "rear", "west")):
	"""Closes the chipped vertical corners where wall planes at depth d meet."""
	for a in faces:
		key = "corner" + a
		k.jamb(FACES[a], 8.0, 0.0, z1, d, d - 0.05, layer, 1, key)


def returns(k, f, u0, u1, z0, z1, d0, d1, layer=CAST, sides="lrbt", density=0.6):
	"""Plain returns of a recess in concrete or steel, arris taken off by 1 cm."""
	b = 0.010
	if "l" in sides: k.sheet(f, [[(u0 - b, d0, z0), (u0, d0 - b, z0), (u0, d1, z0)], [(u0 - b, d0, z1), (u0, d0 - b, z1), (u0, d1, z1)]], layer, density, out=f.r + f.n * 0.05)
	if "r" in sides: k.sheet(f, [[(u1 + b, d0, z0), (u1, d0 - b, z0), (u1, d1, z0)], [(u1 + b, d0, z1), (u1, d0 - b, z1), (u1, d1, z1)]], layer, density, out=-f.r + f.n * 0.05)
	if "b" in sides: k.sheet(f, [[(u0, d0, z0 - b), (u1, d0, z0 - b)], [(u0, d0 - b, z0), (u1, d0 - b, z0)], [(u0, d1, z0 + 0.012), (u1, d1, z0 + 0.012)]], layer, density, out=UP + f.n * 0.05)
	if "t" in sides: k.sheet(f, [[(u0, d0, z1 + b), (u1, d0, z1 + b)], [(u0, d0 - b, z1), (u1, d0 - b, z1)], [(u0, d1, z1), (u1, d1, z1)]], layer, density, out=-UP + f.n * 0.05)


def coping(k, name, z, u0=0.0, u1=8.0, missing=(), stone=0.92, h=0.075, back=0.25, layer=CONCRETE):
	"""Coping stones shifted by frost; the missing ones left their mortar bed."""
	f = FACES[name]
	old, k.tag = k.tag, name
	n = max(1, int(round((u1 - u0) / stone)))
	for i in range(n):
		if i in missing:
			continue
		key = (name, round(z, 2), round(u0, 2), i)
		a, b = u0 + (u1 - u0) * i / n + 0.004, u0 + (u1 - u0) * (i + 1) / n - 0.004
		s, l = 0.022 * (rnd(*key) - 0.5), 0.012 * rnd(*key, "l")
		prof = [(-back + s, z + l), (0.028 + s, z + l), (0.036 + s, z + 0.012 + l), (0.036 + s, z + h - 0.012 + l), (0.024 + s, z + h + l), (-0.11 + s, z + h + 0.02 + l), (-back + s, z + h - 0.005 + l), (-back + s, z + l)]
		k.extrude(f, prof, np.linspace(a, b, 4), layer, v0=0.335 if layer == CONCRETE else None, wobble=0.012, key=str(key), density=0.7)
		stain(f, b - 0.03, b + 0.05, z, 0.7, 0.6)
	k.tag = old


def band(k, f, u0, u1, z, h=0.15, out=0.05, layer=CONCRETE, v0=0.46, step=0.8, d=0.0):
	"""String course with a weathered top and a drip."""
	n = max(1, int(round((u1 - u0) / step)))
	k.extrude(f, [(d - 0.03, z), (d + out - 0.012, z), (d + out, z + 0.012), (d + out, z + h - 0.03), (d - 0.01, z + h)],
		np.linspace(u0, u1, n + 1), layer, v0=v0, wobble=0.008, key=f"band{f.name}{z:.2f}")
	stain(f, u0, u1, z, 0.35, 0.45)


def spall(k, f, u, z, w, h, d, seed, upright=True):
	"""Concrete cover lost over a rusted bar: a ragged, darker scar with a pale broken rim."""
	n = 26
	loop, rim = [], []
	for i in range(n):
		a = 2 * math.pi * i / n
		r = 0.45 + 0.75 * value_noise(3 + math.cos(a) * 1.6, 3 + math.sin(a) * 1.6, int(rnd(seed) * 9999)) + 0.22 * (rnd(seed, i) - 0.5)
		x, y = math.cos(a) * w * 0.5 * r, math.sin(a) * h * 0.5 * r
		loop.append((u + x, z + y))
		rim.append((u + x * 1.10 + 0.004 * math.cos(a), z + y * 1.06 + 0.004 * math.sin(a)))
	k.tint = 1.18
	k.poly(f, rim, [(0, i, i + 1) for i in range(1, n - 1)], d + 0.002, CAST, 0.7)
	k.tint = 0.62
	k.poly(f, loop, [(0, i, i + 1) for i in range(1, n - 1)], d + 0.004, CAST, 0.7)
	k.tint = 1.0
	m = max(1, int((w if upright else h) / 0.22))
	for i in range(m):
		q = (i + 0.5) / m - 0.5 + 0.1 * (rnd(seed, i, "bar") - 0.5)
		long = 0.24 + 0.14 * rnd(seed, i, "long")
		if upright: a, b = (u + q * w * 0.7, z - h * long), (u + q * w * 0.7 + 0.01, z + h * long)
		else: a, b = (u - w * long, z + q * h * 0.7), (u + w * long, z + q * h * 0.7 - 0.012)
		k.tube([f.at(a[0], d + 0.001, a[1]), f.at((a[0] + b[0]) / 2, d + 0.012, (a[1] + b[1]) / 2), f.at(b[0], d + 0.001, b[1])], 0.006, 4, RUST, 0.2, density=0.3)
	stain(f, u - w * 0.25, u + w * 0.25, z - h * 0.2, 0.7, 0.6, "rust")


def louvre(k, f, u0, u1, z0, z1, d, layer=METAL, pitch=0.075):
	"""Pressed steel blades in a frame, one patch."""
	rows = []
	n = max(2, int((z1 - z0) / pitch))
	for i in range(n):
		z = z0 + (z1 - z0) * i / n
		rows += [[(u0, d, z), (u1, d, z)], [(u0, d - 0.035, z + pitch * 0.72), (u1, d - 0.035, z + pitch * 0.72)]]
	rows.append([(u0, d, z1), (u1, d, z1)])
	k.sheet(f, rows, layer, 0.6, out=f.n + UP * 0.3, shift=(0, 0.27) if layer == METAL else (0, 0))
	for a, b in (((u0, z0), (u1, z0)), ((u1, z0), (u1, z1)), ((u1, z1), (u0, z1)), ((u0, z1), (u0, z0))):
		k.bar(f.at(a[0], d + 0.014, a[1]), f.at(b[0], d + 0.014, b[1]), 0.05, 0.05, f.n, layer, 0.27)


def louvre_doors(k, f, u0, u1, z0, z1, d, seed, leaves=2):
	"""Steel plant-room doors: sheet below, blades above, hinges and a hasp."""
	w = (u1 - u0) / leaves
	for i in range(leaves):
		a, b = u0 + i * w + 0.012, u0 + (i + 1) * w - 0.012
		lean = 0.012 * (rnd(seed, i) - 0.5)
		mid = z0 + (z1 - z0) * 0.42
		k.tint = 0.86 + 0.2 * rnd(seed, i, "t")
		k.patch(f.grid([[(a, d + lean, z0 + 0.04), (b, d - lean, z0 + 0.04)], [(a, d + lean, mid), (b, d - lean, mid)]]), [[(0.02, 0.985), (0.02 + (b - a) / 3, 0.985)], [(0.02, 0.985 - mid / 3), (0.02 + (b - a) / 3, 0.985 - mid / 3)]], DOOR, f.n)
		k.tint = 1.0
		louvre(k, f, a + 0.06, b - 0.06, mid + 0.06, z1 - 0.1, d + 0.004)
		for p, q in (((a, z0 + 0.04), (a, z1)), ((b, z1), (b, z0 + 0.04)), ((a, z1 - 0.03), (b, z1 - 0.03)), ((b, mid), (a, mid))):
			k.bar(f.at(p[0], d + 0.02, p[1]), f.at(q[0], d + 0.02, q[1]), 0.07, 0.03, f.n, METAL, 0.27, density=0.4)
		h = a if i == 0 else b
		for z in (z0 + 0.3, z1 - 0.35):
			k.tube([f.at(h, d + 0.03, z), f.at(h, d + 0.03, z + 0.14)], 0.016, 6, RUST, 0.2)
			stain(f, h - 0.03, h + 0.03, z, 0.35, 0.5, "rust")
	k.block(f, u0 + w - 0.11, u0 + w + 0.11, d + 0.02, d + 0.045, 1.02, 1.07, RUST, density=0.4)


def garage_doors(k, f, u0, u1, z1, d, seed, glazed=True, ajar=0.0):
	"""Framed timber leaves with boards below and small panes above."""
	w = (u1 - u0) / 2
	mid = z1 - 0.72 if glazed else z1 - 0.06
	for i in range(2):
		a, b = u0 + i * w + 0.01, u0 + (i + 1) * w - 0.01
		sag = 0.018 * rnd(seed, i) * (1 if i else -1)
		k.upright, k.tint = True, 0.92 + 0.22 * rnd(seed, i, "t")
		k.sheet(f, [[(a, d, 0.05 + max(0, -sag)), (b, d, 0.05 + max(0, sag))], [(a, d, mid), (b, d, mid)]], TIMBER, 0.8, shift=(rnd(seed, i), 0))
		k.upright = False
		for z, h in ((0.10, 0.17), (mid * 0.52, 0.15), (mid - 0.15, 0.15), (z1 - 0.10, 0.09)):
			k.block(f, a, b, d, d + 0.032, z, z + h, TIMBER, density=0.6, shift=rnd(seed, i, z), bevel=0.004)
		for u in (a, b - 0.12):
			k.upright = True
			k.block(f, u, u + 0.12, d, d + 0.034, 0.06, z1 - 0.01, TIMBER, density=0.6, shift=rnd(seed, i, u), bevel=0.004)
			k.upright = False
		for lo, hi, s in ((0.28, mid * 0.5, 1), (mid * 0.55 + 0.12, mid - 0.16, 1)): # braces
			p, q = (a + 0.14, lo), (b - 0.14, hi)
			if i: p, q = (b - 0.14, lo), (a + 0.14, hi)
			k.bar(f.at(p[0], d + 0.026, p[1]), f.at(q[0], d + 0.026, q[1]), 0.10, 0.026, f.n, TIMBER, 0.3)
		if glazed:
			k.window(f, a + 0.12, b - 0.12, mid, z1 - 0.10, d + 0.012, 4, 2, f"{seed}g{i}", broken=0.2, gone=0.12)
			k.interior(f, a + 0.1, b - 0.1, mid, z1 - 0.08, d - 0.08)
		for z in (0.19, mid - 0.075):
			s = a if i == 0 else b
			e = s + (0.6 if i == 0 else -0.6)
			k.bar(f.at(s, d + 0.042, z), f.at(e, d + 0.042, z), 0.05, 0.008, f.n, RUST, 0.2)
			for u in (s + (e - s) * 0.12, s + (e - s) * 0.5, e):
				k.stud(f, u, d + 0.042, z, 0.012, 0.007, 5)
			stain(f, min(s, e), max(s, e), z, 0.3, 0.45, "rust")
	k.tint = 1.0


def cladding(k, f, u0, u1, z0, z1, d, seed, lost=(), sheet_h=1.62, lift=0.03, batten=0.02):
	"""Corrugated sheets on battens, lower rows first, with single sheets lost or slipped."""
	per = 8
	width = (per - 1) * WAVE
	cols = max(1, int(round((u1 - u0 - WAVE) / width)))
	rows = max(1, int(math.ceil((z1 - z0) / (sheet_h - 0.13))))
	high = (z1 - z0 + 0.13 * (rows - 1)) / rows
	z = z0 + 0.12
	while z < z1:
		k.block(f, u0 + 0.02, u0 + cols * width, d, d + batten, z, z + 0.05, TIMBER, density=0.3, caps=False)
		z += 0.85
	for r in range(rows):
		for c in range(cols):
			if (r, c) in lost:
				continue
			slip = -0.09 if rnd(seed, r, c, "slip") < 0.07 and r == 0 and z0 > 0.4 else 0.0
			k.corrugated(f, u0 + c * width, z0 + r * (high - 0.13) + 0.02 * rnd(seed, r, c) + slip, per, high, d + 0.044 + 0.005 * (c % 2) + 0.013 * (r % 2), seed * 100 + r * 10 + c,
				lift=lift * (1.0 if r == 0 else 0.4), turn=0.010 * (rnd(seed, r, c, "t") - 0.5))
	stain(f, u0, u0 + cols * width, z0, 1.0, 0.6, "rust")
	return u0 + cols * width


def ladder(k, f, u, z0, z1, top, d=SIDE, w=0.42):
	"""Fire ladder on stand-offs, its lowest rungs cut away."""
	for q in (u, u + w):
		k.bar(f.at(q, 0.135, z0), f.at(q, 0.135, z1), 0.014, 0.055, f.n, RUST, 0.4, density=0.5)
		k.tube([f.at(q, 0.108, z1 - 0.05), f.at(q, 0.02, z1 + 0.2), f.at(q, -0.35, z1 + 0.2), f.at(q, -0.55, z1), f.at(q, -0.55, top)], 0.017, 5, RUST, 0.4)
		z = z0 + 0.35
		while z < z1 - 0.5:
			k.bar(f.at(q, d, z), f.at(q, 0.11, z), 0.045, 0.008, UP, RUST, 0.3)
			k.block(f, q - 0.05, q + 0.05, d, d + 0.01, z - 0.06, z + 0.06, RUST, density=0.4)
			stain(f, q - 0.05, q + 0.05, z - 0.05, 0.9, 0.85, "rust")
			z += 1.8
	z = z0 + 0.17
	while z < z1 - 0.1:
		k.tube([f.at(u, 0.108, z), f.at(u + w, 0.108, z)], 0.0105, 4, RUST, 0.4, density=0.3)
		z += 0.29


def fuse_box(k, f, u, z, d, w=0.28, h=0.46, foot=True):
	k.block(f, u - w / 2, u + w / 2, d, min(0.10, d + 0.12), z, z + h, METAL, v0=0.17, density=0.8, bevel=0.012)
	k.block(f, u - w / 2 + 0.03, u - w / 2 + 0.05, min(0.10, d + 0.12), min(0.115, d + 0.135), z + h * 0.4, z + h * 0.6, RUST, density=0.3)
	if foot: k.tube([f.at(u, d + 0.05, z), f.at(u, d + 0.05, 0.0)], 0.018, 6, METAL, 0.27)
	stain(f, u - w / 2, u + w / 2, z, 0.7, 0.7, "rust")


def grille(k, f, u0, u1, z0, z1, d):
	"""Burglar bars let into the reveals."""
	n = max(2, int((u1 - u0) / 0.13))
	for i in range(1, n):
		u = u0 + (u1 - u0) * i / n
		k.tube([f.at(u, d, z0), f.at(u, d, z1)], 0.009, 4, RUST, 0.3, density=0.3)
	for z in (z0 + (z1 - z0) * 0.3, z0 + (z1 - z0) * 0.72):
		k.bar(f.at(u0, d + 0.012, z), f.at(u1, d + 0.012, z), 0.04, 0.008, f.n, RUST, 0.3)


def boards(k, f, u0, u1, z0, z1, d, seed, lost=(3,)):
	"""Planks nailed across an opening."""
	z, i = z0 + 0.02, 0
	while z < z1 - 0.1:
		if i not in lost:
			t = 0.022 * (rnd("board", seed, i) - 0.5) + (0.08 if i == 5 else 0.0)
			hgt = 0.155 + 0.03 * rnd("bh", seed, i)
			l0, l1 = u0 + 0.02 + 0.05 * rnd("l", seed, i), u1 - 0.02 - 0.06 * rnd("r", seed, i)
			q = [(d - 0.02 * rnd("c", seed, i, n)) for n in range(4)]
			dz = (l1 - l0) * t
			k.tint = 1.05 + 0.45 * rnd("tone", seed, i)
			row, su = int(rnd("row", seed, i) * 14), rnd(seed, i, "s")
			k.patch(f.grid([[(l0, q[0], z), (l1, q[1], z + dz)], [(l0, q[2], z + hgt), (l1, q[3], z + dz + hgt)]]),
				[[(su, (row + 0.97) * BOARD), (su + 0.95, (row + 0.97) * BOARD)], [(su, (row + 0.05) * BOARD), (su + 0.95, (row + 0.05) * BOARD)]], TIMBER, f.n, density=0.9)
			for s in (l0 + 0.06, l1 - 0.06):
				k.stud(f, s, max(q) + 0.004, z + hgt * 0.5 + (dz if s > (l0 + l1) / 2 else 0), 0.009, 0.004, 5)
			k.sheet(f, [[(l0, q[2], z + hgt), (l1, q[3], z + dz + hgt)], [(l0, q[2] - 0.025, z + hgt), (l1, q[3] - 0.025, z + dz + hgt)]], TIMBER, out=UP, density=0.4)
			k.tint = 1.0
		z += 0.185
		i += 1


def blocked(k, f, u0, u1, z0, z1, d, seed, layer=COMMON, tint=1.12, rise=0.0):
	"""An opening closed later in other brick, with a sill left over from the window."""
	h = opening(k, f, u0, u1, z0, z1, d, layer if layer in MASONRY else COMMON, rise=rise, inner=False)
	k.tint = tint
	k.wall(f, u0, u1, z0, z1, d - 0.06 - 0.03 * rnd(seed), layer)
	k.tint = 1.0
	return h


def head(k, f, u0, u1, z, d, h=0.225, out=0.012, lap=0.2, layer=CONCRETE, seed="h"):
	k.extrude(f, [(d, z), (d + out, z), (d + out, z + h), (d, z + h)], np.linspace(u0 - lap, u1 + lap, 4), layer, v0=0.46, wobble=0.005, key=f"{seed}{u0}{z}")


# --- roofs ------------------------------------------------------------------------------------

def roof_deck(k, h, seed, along="x", patches=3, edge=0.25, fillet=0.09):
	"""Tarred gravel felt: lapped widths, later patches, a fillet up to the parapet and an outlet."""
	old, k.tag = k.tag, "roof"
	r, up = ((1, 0, 0), (0, 1.0, 0)) if along == "x" else ((0, 1, 0), (-1.0, 0, 0))
	o = (-4, -4, 0) if along == "x" else (4, -4, 0)
	top = SlopeFace(Face("top", o, r, (0, 0, 1)), np.array(up, float))
	us = np.linspace(0.0, 8.0, 9)
	wave = lambda u, i: 0.0 if i in (0, 8) else 0.03 * (value_noise(u * 1.1, i * 7.0, seed) - 0.5)
	for i in range(8):
		k.tint = 0.86 + 0.26 * rnd(seed, "felt", i)
		lap = [[(u, h + 0.002, i + wave(u, i)) for u in us], [(u, h + 0.011, i + wave(u, i) + 0.003) for u in us]]
		k.far = 0
		k.sheet(top, lap, SCREED, density=0.3)
		k.far = None
		rows = [[(u, h + 0.011, i + wave(u, i) + 0.003) for u in us], [(u, h + 0.003, i + 1 + wave(u, i + 1)) for u in us]]
		k.sheet(top, rows, SCREED, density=0.45, shift=(rnd(seed, i), rnd(seed, i, "v")))
	for i in range(patches):
		w, q = 0.6 + 0.9 * rnd(seed, "pw", i), 0.5 + 0.7 * rnd(seed, "ph", i)
		u, v = 0.7 + (6.4 - w) * rnd(seed, "pu", i), 0.7 + (6.4 - q) * rnd(seed, "pv", i)
		t = 0.05 * (rnd(seed, "pt", i) - 0.5)
		k.tint = 0.66 if rnd(seed, "new", i) < 0.6 else 1.3
		ring = [[(u, h + 0.016, v), (u + w, h + 0.016, v + t * w)], [(u - t * q, h + 0.016, v + q), (u + w - t * q, h + 0.016, v + q + t * w)]]
		k.sheet(top, ring, SCREED, density=0.5, shift=(rnd(i, seed), 0.3))
	k.tint = 0.8
	for name, f in FACES.items():
		k.sheet(f, [[(edge, -edge - 0.17, h + 0.008), (8 - edge, -edge - 0.17, h + 0.008)], [(edge, -edge, h + fillet), (8 - edge, -edge, h + fillet)]], SCREED, density=0.4, out=UP + f.n * -0.4)
	k.tint = 1.0
	k.tag = old


def parapet_walls(k, h, top, layer, names=("front", "side", "rear", "west"), back=0.22):
	"""Inner faces of a low parapet."""
	for name in names:
		f = FACES[name]
		k.sheet(f, [[(0, -back, h), (8, -back, h)], [(0, -back, top), (8, -back, top)]], layer, 0.4, out=-f.n)


# --- ground line ------------------------------------------------------------------------------

WEED = 15
SPRITES = 8 # 4 x 2 in weeds.png; the last three are dry grass


def weed(k, f, u, d, z, size, sprite, seed, planes=2):
	"""A plant as crossed cards, bent away from the wall."""
	c, r = sprite % 4, sprite // 4
	old, k.tag = k.tag, "skirt"
	k.tint = 0.75 + 0.5 * rnd(seed, "tone")
	for i in range(planes):
		a = (rnd(seed, "a") - 0.5) * 0.9 + i * 1.35
		du, dd = math.cos(a) * size * 0.5, math.sin(a) * size * 0.5
		dd = max(-d + 0.004, min(dd, 0.145 - d)) if d < 0.15 else dd
		lean = 0.25 * size * rnd(seed, i, "lean")
		lean = min(lean, 0.145 - d - abs(dd)) if d < 0.15 else lean
		top = [f.at(u - du, max(0.004, d - dd) + max(0, lean), z + size), f.at(u + du, max(0.004, d + dd) + max(0, lean), z + size)]
		low = [f.at(u - du, max(0.004, d - dd), z - 0.01), f.at(u + du, max(0.004, d + dd), z - 0.01)]
		k.patch([low, top], [[(c / 4 + 0.004, (r + 0.995) / 2), ((c + 1) / 4 - 0.004, (r + 0.995) / 2)], [(c / 4 + 0.004, (r + 0.01) / 2), ((c + 1) / 4 - 0.004, (r + 0.01) / 2)]],
			WEED, f.n + UP * 1.2, density=0.25, surface=GROUND, extra=rnd(seed, "dry"))
		k.charts[-1]["pin"] = (f.name, u)
	k.tint, k.tag = 1.0, old


def stone(k, at, size, seed, layer=DEBRIS):
	"""Lump of masonry, one faceted patch lying on the ground."""
	n = 5
	at = np.asarray(at, float)
	turn = rnd(seed, "t") * 6.28
	rows, uv = [], []
	for j, (r, z) in enumerate(((1.0, -0.12), (0.92, 0.34), (0.45, 0.62), (0.0, 0.66))):
		line = []
		for i in range(n + 1):
			a = turn + 2 * math.pi * (i % n) / n
			q = size * 0.5 * r * (0.72 + 0.5 * rnd(seed, i % n, min(j, 2)))
			line.append(at + np.array([math.cos(a) * q, math.sin(a) * q * 0.75, z * size * (0.7 + 0.4 * rnd(seed, "h", i % n if j < 3 else 0))]))
		rows.append(line)
		uv.append([(rnd(seed) + i / n * size * 2.5 / TILE[layer], rnd(seed, "v") + j * size * 0.4 / TILE[layer]) for i in range(n + 1)])
	rows = np.array(rows)
	k.patch(rows, uv, layer, (rows - at - np.array([0, 0, 0.1 * size])) , density=0.3, extra=1.0)


def fallen_brick(k, at, seed, half=False):
	b = BRICKS["long"][int(rnd(seed) * len(BRICKS["long"]))]
	l, w, h = (0.11 if half else 0.215), 0.10, 0.063
	a = rnd(seed, "a") * 6.28
	x, y = np.array([math.cos(a), math.sin(a), 0]), np.array([-math.sin(a), math.cos(a), 0])
	z = np.array([0, 0, 1.0]) + x * 0.10 * (rnd(seed, "tip") - 0.5)
	p = lambda i, j, q: np.asarray(at, float) + x * l * (i - 0.5) + y * w * (j - 0.5) + z * h * q
	v0, v1 = b[2] / 39 + 0.001, (b[2] + 1) / 39 - 0.002
	u1 = b[0] + (b[1] - b[0]) * (0.5 if half else 1.0)
	k.patch([[p(0, 0, 1), p(1, 0, 1)], [p(0, 1, 1), p(1, 1, 1)]], [[(b[0], v1), (u1, v1)], [(b[0], v0), (u1, v0)]], BRICK, UP, density=0.4, extra=1.0)
	ring = [(0, 0), (1, 0), (1, 1), (0, 1), (0, 0)]
	k.patch([[p(i, j, -0.1) for i, j in ring], [p(i, j, 1) for i, j in ring]], [[(b[0] + (u1 - b[0]) * q, v) for q in (0, 1, 0.6, 1, 0)] for v in (v1, v0)], BRICK,
		np.array([[-x - y, x - y, x + y, y - x, -x - y]] * 2), density=0.3, extra=1.0)


def flag(k, f, u0, u1, d0, d1, seed):
	"""A paving slab that broke and tipped: two pieces, a few cm proud of the pavement."""
	q0, q1 = 0.25 + 0.5 * rnd(seed, 0), 0.25 + 0.5 * rnd(seed, 1)
	top = SlopeFace(Face("skirt", f.at(0, 0, 0), f.r, (0, 0, 1)), f.n)
	a, b = u0 + (u1 - u0) * q0, u0 + (u1 - u0) * q1
	for i, (p, s) in enumerate((([(u0, d0), (a - 0.008, d0), (b - 0.008, d1), (u0, d1)], 1), ([(a + 0.008, d0), (u1, d0), (u1, d1), (b + 0.008, d1)], -1))):
		c = np.mean(p, axis=0)
		tu, td, rise = 0.10 * (rnd(seed, i, "u") - 0.5), 0.09 * (rnd(seed, i, "d") - 0.3), 0.006 + 0.016 * rnd(seed, i, "z")
		z = [max(-0.01, min(0.05, rise + (u - c[0]) * tu + (d - c[1]) * td)) for u, d in p]
		k.tint = 0.72 + 0.25 * rnd(seed, i, "t")
		pts = [top.at(u, h, d) for (u, d), h in zip(p, z)]
		uv = [(u / 2.71 + rnd(seed), d / 2.71 + rnd(seed, "v")) for u, d in p]
		k.patch([[pts[0], pts[1]], [pts[3], pts[2]]], [[uv[0], uv[1]], [uv[3], uv[2]]], CAST, UP, density=0.45)
		low = [q - np.array([0, 0, 0.06]) for q in pts]
		ring = [3, 0, 1, 2, 3]
		mid = np.mean(pts, axis=0)
		k.patch([[low[j] for j in ring], [pts[j] for j in ring]], [[(uv[j][0] + uv[j][1], 0.3) for j in ring], [(uv[j][0] + uv[j][1], 0.28) for j in ring]], CAST,
			np.array([[pts[j] - mid for j in ring]] * 2), density=0.3)
	k.tint = 1.0


def ground(k, runs, causes, seed, slabs=3, litter=1.0):
	"""Silt, rubble, weeds and broken paving at the foot of the walls. causes: (face, u, reach, strength, kind)
	with kind wet (a pipe or gutter above), brick (masonry falls here), render (the coat falls here)."""
	old, k.tag = k.tag, "skirt"
	for fi, (name, u0, u1) in enumerate(runs):
		f = FACES[name]
		mine = [c for c in causes if c[0] == name]
		pull = lambda u, kinds=None: sum(s * math.exp(-((u - c) / w) ** 2) for _, c, w, s, kind in mine if kinds is None or kind in kinds)
		us = np.linspace(u0, u1, max(3, int((u1 - u0) / 0.13)))
		ts = (0.0, 0.10, 0.24, 0.45, 0.72, 1.0)
		rows, cover = [[] for _ in ts], []
		for u in us:
			base = value_noise(u * 1.1, 0.0, seed + fi * 7) ** 2
			fine = value_noise(u * 6.0, 2.0, seed + fi * 7)
			own = pull(u)
			h = 0.014 + 0.055 * base + 0.014 * fine + 0.065 * own
			w = 0.12 + 0.30 * base + 0.07 * fine + 0.26 * own
			end = min(1.0, (u - u0) / 0.15, (u1 - u) / 0.15) if u0 > 0.05 or u1 < 7.95 else 1.0
			h, w = min(h, 0.12) * max(end, 0.1), min(w, 0.49) * max(end, 0.25)
			for i, t in enumerate(ts):
				rough = 0.012 * (value_noise(u * 9.0, t * 4.0, seed + 3) - 0.5) * (1 - t)
				rows[i].append((u, -0.03 + (w + 0.03) * t, 0.003 + h * (1 - t) ** 1.7 + max(rough, -0.003)))
		k.tint = 0.85 + 0.2 * rnd(seed, fi)
		k.patch(f.grid(rows), [[(u / 2 + 0.31 * fi, t * 0.16 + 0.2 * fi) for u in us] for t in ts], DEBRIS, f.n * 0.3 + UP, smooth=True, density=0.4, surface=GROUND)
		k.charts[-1].update(fade=[1.0 - t for t in ts], run=(name, u0, u1))
		k.tint = 1.0
		length = u1 - u0
		for i in range(int(length * 9 * litter)): # what fell off, close to where it fell
			u = u0 + 0.05 + (length - 0.1) * rnd(seed, name, i, "u")
			if rnd(seed, name, i, "keep") > 0.16 + 0.9 * pull(u, ("brick", "render")):
				continue
			d = 0.02 + 0.36 * rnd(seed, name, i, "d") ** 1.8
			size = 0.025 + 0.075 * rnd(seed, name, i, "s") ** 2
			if d > 0.12: size = min(size, 0.05)
			if rnd(seed, name, i, "kind") < 0.28 and pull(u, ("brick",)) > 0.15:
				fallen_brick(k, f.at(u, min(d + 0.05, 0.4), 0.004), (seed, name, i), half=rnd(i, seed) < 0.65)
			else:
				k.tint = 0.8 + 0.5 * rnd(i, name)
				stone(k, f.at(u, d, 0.002), size, (seed, name, i), PLASTER if pull(u, ("render",)) > 0.2 and i % 3 else DEBRIS)
				k.tint = 1.0
		for i in range(int(length * 10)): # weeds need water and dirt
			u = u0 + 0.04 + (length - 0.08) * rnd(seed, name, i, "wu")
			if rnd(seed, name, i, "grow") > 0.06 + 0.85 * pull(u, ("wet",)) + 0.35 * value_noise(u * 0.9, 5.0, seed) :
				continue
			size = 0.10 + 0.19 * rnd(seed, name, i, "ws") * (0.6 + min(pull(u, ("wet",)), 1.0))
			weed(k, f, u, 0.03 + 0.05 * rnd(seed, name, i, "wd"), 0.01, size, int(rnd(seed, name, i, "wk") * SPRITES), (seed, name, i))
	names = [r for r in runs]
	for i in range(slabs):
		name, u0, u1 = names[int(rnd(seed, "slab", i) * len(names))]
		if u1 - u0 < 1.0:
			continue
		u = u0 + 0.1 + (u1 - u0 - 0.9) * rnd(seed, "su", i)
		flag(k, FACES[name], u, u + 0.45 + 0.25 * rnd(seed, "sw", i), 0.05, 0.47, (seed, "f", i))
		for j in range(3): # weeds find the crack
			weed(k, FACES[name], u + 0.2 + 0.2 * rnd(seed, i, j), 0.16 + 0.2 * rnd(seed, i, j, "d"), 0.01, 0.05 + 0.02 * rnd(j, i), 5 + j % 3, (seed, i, j, "crack"))
	k.tag = old
