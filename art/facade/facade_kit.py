"""Parts for industrial facades. Everything is made of patches (point grids) so each one gets a clean
lightmap chart and a known position per texel. Blender axes, metres.
Face coordinates: u right as seen from outside, d outwards from the collision plane, z up."""
import json
import math
import os

import numpy as np

BRICK, COMMON, CONCRETE, PLASTER, SHEET, TIMBER, METAL, SASH, DOOR, DEBRIS, RUST, SCREED, CAST, PALE = range(14)
INTERIOR = 14 # SCREED is the tarred roof, CAST board-marked concrete, PALE grey stock brick
MASONRY = (BRICK, COMMON, PALE)
GLASS, GROUND = 1, 2 # surfaces next to the shell
CH = 3.0 / 39.0 # brick course of the scan
TILE = [3.0, 30 * CH, 3.0, 3.2, 1.8, 1.57, 3.0, 3.0, 3.0, 2.0, 2.2, 2.2, 2.71, 22 * CH]
WAVE = 1.8 / 16.0
SLAT = 48.1 / 2048.0
BOARD = 1 / 14.0
BRICKS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "bricks.json")))
PALE_LONG = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "bricks_pale.json")))["long"]


def course(z):
	return round(z / CH) * CH


def rnd(*key):
	"""Repeatable random number per key."""
	h = 2166136261
	for k in key:
		for b in str(k).encode():
			h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	h ^= h >> 15
	h = (h * 2246822519) & 0xFFFFFFFF
	h ^= h >> 13
	return (h & 0xFFFFFF) / float(0x1000000)


class Face:
	def __init__(self, name, origin, right, normal):
		self.name = name
		self.o, self.r, self.n = (np.array(v, float) for v in (origin, right, normal))

	def at(self, u, d, z):
		return self.o + self.r * u + self.n * d + np.array([0, 0, 1.0]) * z

	def grid(self, rows):
		return np.array([[self.at(*p) for p in row] for row in rows])


class Kit:
	def __init__(self):
		self.charts = []
		self.tint, self.paint, self.density, self.tag = 1.0, 0.0, 1.0, ""
		self.upright = False # boards run up instead of across
		self.pane = (0.5, 0.5, 0.5) # random numbers one pane of glass shares
		self.part = 0 # which mesh of the file a chart belongs to
		self.far = None # last level of detail this part is drawn in (None: decided by its size)
		self.coarse = False # few arris samples, for the sides nobody walks past

	def patch(self, points, uv, layer, out, smooth=False, density=None, surface=0, extra=0.0):
		"""points (m, n, 3); uv in tile units, v from the top of the scan; out is the side to look from."""
		p = np.asarray(points, float)
		if layer == TIMBER and self.upright:
			uv = np.asarray(uv, float)[..., ::-1]
		self.charts.append(dict(p=p, uv=np.asarray(uv, float), layer=layer, out=np.broadcast_to(np.asarray(out, float), p.shape),
			smooth=smooth, dens=(density or 1.0) * self.density, tint=self.tint, paint=self.paint, surf=surface,
			tag=self.tag, extra=extra, tris=None, far=self.far, pane=self.pane, part=self.part))

	def sheet(self, face, rows, layer, density=None, smooth=False, out=None, shift=(0, 0), rot=False, extra=0.0):
		"""A patch given in face coordinates, textured straight on in world scale (z = 0 is a brick joint)."""
		t = TILE[layer] if layer < INTERIOR else 1.0
		uv = [[((b, a) if rot else (a, b)) for a, b in ((a / t + shift[0], b / t + shift[1]) for a, b in row)]
			for row in self._unfold(face, np.array(rows, float), face.n if out is None else np.asarray(out, float))]
		self.patch(face.grid(rows), uv, layer, face.n if out is None else out, smooth, density, extra=extra)

	@staticmethod
	def _unfold(face, q, out):
		"""Metres across and down for every point of a sheet, so that sides, ledges and soffits keep the size of
		their bricks as well: depth counts along with u on a return and along with z on a ledge."""
		u, d, z = q[..., 0], q[..., 1], q[..., 2]
		level = np.ptp(d, axis=1).max() < 1e-6 and np.ptp(z, axis=1).max() < 1e-6
		if level and np.ptp(d[:, 0]) > 1e-6: # a profile drawn along the wall
			dd, dz = np.diff(d[:, 0]), np.diff(z[:, 0])
			main = int(np.argmax(np.abs(dz)))
			if abs(dz[main]) > 1e-3 and abs(dz[main]) >= abs(dd[main]):
				way, at = np.sign(dz[main]), main # the upright part keeps the courses of the wall
			else:
				at = int(np.argmax(d[:, 0]))
				way = np.sign(d[-1, 0] - d[0, 0]) * (-1 if out[2] > 0 else 1)
			path = np.concatenate([[0], np.cumsum(np.hypot(dd, dz))]) * way
			return np.stack([u - d[at, 0], np.broadcast_to((-z[at, 0] - (path - path[at]))[:, None], u.shape)], -1)
		# Going in on a return that faces left, u falls or stands still, so depth has to count the other way.
		if np.ptp(d) > 1e-6 and out @ face.r < -0.3:
			return np.stack([u + d - 2 * d.max(), -z], -1)
		return np.stack([u - d, -z], -1)

	def poly(self, face, outline_points, tris, d, layer, density=None):
		"""Flat triangulated shape in the plane of a face."""
		pts = np.array(outline_points, float)
		low, high = pts.min(0), pts.max(0)
		grid = face.grid([[(low[0], d, low[1]), (high[0], d, low[1])], [(low[0], d, high[1]), (high[0], d, high[1])]])
		self.sheet(face, [[(low[0], d, low[1]), (high[0], d, low[1])], [(low[0], d, high[1]), (high[0], d, high[1])]], layer, density)
		c = self.charts[-1]
		c["p"] = grid
		span = np.maximum(high - low, 1e-6)
		t = TILE[layer]
		c["tris"] = (np.array([face.at(u, d, z) for u, z in pts]), (pts - low) / span,
			np.array([(u / t, -z / t) for u, z in pts]), tris)

	# --- masonry ------------------------------------------------------------------------------

	def chip(self, key, k):
		"""Loss at an arris, two samples per course: mortar joints sit back, a few bricks are knocked off."""
		big = rnd(key, "chip", k // 2)
		loss = 0.0095 + 0.004 * rnd(key, k) if k % 2 == 0 else 0.0025 + 0.004 * rnd(key, k)
		if big < 0.055:
			loss += (0.012 + 0.035 * rnd(key, "deep", k // 2)) * (1.0 if k % 2 else 0.55)
		return loss

	def rows(self, z0, z1, fine=True):
		if not fine:
			return [z0, z1]
		h = CH / 2
		inner = [k * h for k in range(int(math.floor(z0 / h)) + 1, int(math.ceil(z1 / h - 1e-6)))
			if (k % 8 == 0 if self.coarse else (k % (1 if k * h < 2.9 else 2 if k * h < 6.0 else 4) == 0))]
		return [z0] + [z for z in inner if z0 + 0.004 < z < z1 - 0.004] + [z1]

	def loss(self, key, z):
		return self.chip(key, int(round(z / (CH / 2))))

	def wall(self, face, u0, u1, z0, z1, d, layer, holes=(), left=None, right=None):
		"""Wall plane with rectangular holes. left / right name a chipped arris (or None for a plain edge)."""
		us = sorted({u0, u1, *[h[0] for h in holes], *[h[1] for h in holes]})
		zs = sorted({z0, z1, *[h[2] for h in holes], *[h[3] for h in holes], *[h[4] for h in holes if len(h) > 4]})
		# Above the springing of an arch the hole is filled again, so its edge is plain there.
		open_at = lambda u, z: any(h[0] < u < h[1] and h[2] < z < (h[4] if len(h) > 4 else h[3]) for h in holes)
		is_hole = lambda u, z: any(h[0] < u < h[1] and h[2] < z < h[3] for h in holes)
		for i in range(len(us) - 1):
			a, b, mid = us[i], us[i + 1], (us[i] + us[i + 1]) / 2
			start = None
			for j in range(len(zs)):
				z_mid = (zs[j] + zs[j + 1]) / 2 if j < len(zs) - 1 else None
				solid = z_mid is not None and not is_hole(mid, z_mid)
				edges = None
				if solid:
					lk = left if i == 0 else None if layer not in MASONRY else (f"{face.name}{a:.3f}" if open_at((us[i - 1] + a) / 2, z_mid) else None)
					rk = right if i == len(us) - 2 else None if layer not in MASONRY else (f"{face.name}{b:.3f}" if open_at((b + us[i + 2]) / 2, z_mid) else None)
					edges = (lk, rk)
				if start and start[1] != edges:
					self._panel(face, a, b, start[0], zs[j], d, layer, *start[1])
					start = None
				if edges and not start:
					start = (zs[j], edges)

	def _panel(self, face, a, b, z0, z1, d, layer, lk, rk):
		rows = []
		for z in self.rows(z0, z1, bool(lk or rk)):
			l = a + (self.loss(lk, z) if lk else 0)
			r = b - (self.loss(rk, z) if rk else 0)
			rows.append([(l, d, z), (r, d, z)])
		self.sheet(face, rows, layer)

	def jamb(self, face, u, z0, z1, d0, d1, layer, side, key=None):
		"""Chipped arris plus the return behind it. side = +1 when the return faces right."""
		key = key or f"{face.name}{u:.3f}"
		bevel, back = [], []
		for z in self.rows(z0, z1):
			c = self.loss(key, z)
			front = (u - side * c, d0, z) # wall side of the arris
			inner = (u, d0 - c * 0.9, z)
			bevel.append([front, inner])
			back.append([inner, (u, d1, z)])
		out = face.r * side
		self.sheet(face, bevel, layer, out=out + face.n)
		self.sheet(face, back, layer, out=out)

	def arch(self, face, u0, u1, spring, rise, d, depth, layer, top):
		"""Segmental head: ring of bricks on edge, soffit, and the wall between the ring and `top`."""
		w = u1 - u0
		radius = (w * w / 4 + rise * rise) / (2 * rise)
		cu, cz = (u0 + u1) / 2, spring + rise - radius
		half = math.asin(w / 2 / radius)
		n = max(8, int(round(2 * half * radius / CH)))
		layer = PALE if layer == PALE else BRICK # rings and teeth are cut from measured bricks
		arc = [(-half + 2 * half * i / n) for i in range(n + 1)]
		inner = [(cu + radius * math.sin(a), cz + radius * math.cos(a)) for a in arc]
		self.sheet(face, [[(u, d, z) for u, z in inner], [(u, d, top) for u, _ in inner]], layer)
		ring = 0.225
		t = TILE[layer]
		skew = rnd(face.name, u0, spring)
		for i in range(n): # each voussoir on its own, a little out of line
			lift = 0.005 + 0.009 * rnd(face.name, u0, spring, i)
			gap = 0.0005 / radius
			a, b = arc[i] + gap, arc[i + 1] - gap
			r0, r1 = radius - 0.002 * rnd(i, u0), radius + ring - 0.008 * rnd(i, "o", u0)
			stones = BRICKS["long"] if layer != PALE else PALE_LONG
			f = lambda ang, r, dd: (cu + r * math.sin(ang), dd, cz + r * math.cos(ang))
			stone = stones[int(rnd(u0, spring, i, "b") * len(stones))]
			n_rows = 39.0 if layer != PALE else 22.0
			v, band = stone[2] / n_rows, 0.02 / n_rows
			rows = [[f(a, r0, d - 0.01), f(a, r1, d - 0.01)], [f(a, r0, d + lift), f(a, r1, d + lift)],
				[f(b, r0, d + lift), f(b, r1, d + lift)], [f(b, r0, d - 0.01), f(b, r1, d - 0.01)]]
			us = [stone[0], stone[1]] if rnd(i, "flip", u0) < 0.5 else [stone[1], stone[0]]
			vs = [v + band, v + band * 2, v + 1 / n_rows - band * 2, v + 1 / n_rows - band]
			self.patch(face.grid(rows), [[(uu, vv) for uu in us] for vv in vs], layer, face.n * 2 + np.array([0, 0, 0.01]), density=0.8, extra=1.0)
		soffit = [[(u, d + 0.004, z) for u, z in inner], [(u, depth, z) for u, z in inner]]
		self.patch(face.grid(soffit), [[(q, i * CH / t) for i in range(n + 1)] for q in (0.0, abs(depth - d) / t)], layer,
			np.array([0, 0, -1.0]), smooth=True, extra=1.0)

	def dentils(self, face, u0, u1, z, d0, d1, layer, width=0.108, courses=2):
		layer = BRICK
		n = int(round((u1 - u0) / (width * 2)))
		step = (u1 - u0) / n
		for i in range(n):
			a = u0 + i * step + step * 0.25
			if rnd(face.name, "dentil", z, i) < 0.03:
				continue
			j = 0.006 * (rnd(face.name, z, i) - 0.5)
			b, q = a + step * 0.5, d1 + j
			for c in range(courses):
				s = BRICKS["short"][int(rnd(face.name, i, c, z) * len(BRICKS["short"]))]
				y0, y1 = z + c * CH, z + (c + 1) * CH
				v0, v1 = s[2] / 39.0, (s[2] + 1) / 39.0
				self.patch(face.grid([[(a, d0, y0), (a, q, y0), (b, q, y0), (b, d0, y0)], [(a, d0, y1), (a, q, y1), (b, q, y1), (b, d0, y1)]]),
					[[(s[0] + (x - s[0]) * 1.0, v) for x in (s[0], s[0] + 0.012, s[1] - 0.012, s[1])] for v in (v1, v0)], layer, np.array([[-face.r, face.n, face.n, face.r]] * 2) + face.n * 0.2, extra=1.0)
			self.sheet(face, [[(a, d0, z), (b, d0, z)], [(a, q, z), (b, q, z)]], layer, out=np.array([0, 0, -1.0]))

	# --- generic solids -----------------------------------------------------------------------

	def block(self, face, u0, u1, d0, d1, z0, z1, layer, v0=None, density=None, bevel=0.0, caps=True, shift=None):
		"""Box against a face. The profile bottom-front-top is one chart, the ends are two more."""
		if layer in (METAL, RUST) and z1 - z0 > 0.6 and u1 - u0 < 0.2: # upright steel: the rolling direction runs up
			u = (u0 + u1) / 2
			self.bar(face.at(u, d1, z0), face.at(u, d1, z1), u1 - u0, d1 - d0, face.n, layer, 0.27, density or 0.5)
			return
		self.extrude(face, [(d0, z0), (d1 - bevel, z0), (d1, z0 + bevel), (d1, z1 - bevel), (d1 - bevel, z1), (d0, z1)] if bevel
			else [(d0, z0), (d1, z0), (d1, z1), (d0, z1)], [u0, u1], layer, v0, density, caps, shift=shift)

	def extrude(self, face, profile, us, layer, v0=None, density=None, caps=True, wobble=0.0, shift=None, key="x"):
		t = TILE[layer]
		s = [0.0]
		for a, b in zip(profile, profile[1:]):
			s.append(s[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
		total = s[-1]
		off = shift if shift is not None else rnd(face.name, us[0], profile[0][1])
		base = v0 if v0 is not None else -profile[-1][1] / t
		cd = sum(p[0] for p in profile) / len(profile)
		cz = sum(p[1] for p in profile) / len(profile)
		rows, uv, outs = [], [], []
		for i, (d, z) in enumerate(profile):
			line = []
			for k, u in enumerate(us):
				w = wobble * (rnd(key, i, k, us[0]) - 0.5) if 0 < i < len(profile) - 1 else 0.0
				line.append((u, d + w, z + w * 0.6))
			rows.append(line)
			uv.append([(u / t + off, base + (total - s[i]) / t) for u in us])
			outs.append([face.n * (d - cd) * 3 + np.array([0, 0, z - cz])] * len(us))
		self.patch(face.grid(rows), uv, layer, np.array(outs), density=density)
		if caps:
			for u, sign, k in ((us[0], -1, 0), (us[-1], 1, len(us) - 1)):
				m = len(profile) // 2
				lower, upper = profile[:m], profile[m:][::-1]
				while len(lower) < len(upper): lower = lower + [lower[-1]]
				while len(upper) < len(lower): upper = upper + [upper[-1]]
				grid = [[(u, d, z) for d, z in lower], [(u, d, z) for d, z in upper]]
				uvc = [[(d / t + off, base + (profile[-1][1] - z) / t) for d, z in q] for q in (lower, upper)]
				self.patch(face.grid(grid), uvc, layer, face.r * sign, density=density)

	def bar(self, a, b, w, h, out, layer=SASH, v0=0.275, density=0.35):
		"""Flat steel or timber section between two points, front and both edges."""
		a, b, out = (np.asarray(x, float) for x in (a, b, out))
		side = np.cross(b - a, out)
		side /= max(np.linalg.norm(side), 1e-9)
		n = out / np.linalg.norm(out)
		ends = [-side * w / 2 - n * h, -side * w / 2, side * w / 2, side * w / 2 - n * h]
		length = float(np.linalg.norm(b - a))
		off = rnd(*np.round(a, 2), *np.round(b, 2))
		t = TILE[layer]
		across = np.array([0, h, h + w, 2 * h + w]) / t
		pts = np.array([[a + e, b + e] for e in ends])
		self.patch(pts, [[(off, v0 + q), (off + length / t, v0 + q)] for q in across], layer,
			np.array([[e + n * h * 0.5] * 2 for e in ends]), density=density)
		self.charts[-1]["core"] = (1, 2) # from afar only the front is drawn

	def tube(self, path, r, sides, layer, v0=None, density=0.5, up=None):
		path = [np.asarray(p, float) for p in path]
		t = TILE[layer]
		rows, outs, uv, s = [], [], [], 0.0
		off = rnd(*np.round(path[0], 2))
		for i, p in enumerate(path):
			f = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
			f /= np.linalg.norm(f)
			ref = np.array([0, 0, 1.0]) if abs(f[2]) < 0.9 else np.array([1.0, 0, 0])
			x = np.cross(f, ref); x /= np.linalg.norm(x)
			y = np.cross(f, x)
			ring = [x * math.cos(q) + y * math.sin(q) for q in np.linspace(0, 2 * math.pi, sides + 1)]
			if i:
				s += np.linalg.norm(p - path[i - 1])
			rows.append([p + e * r for e in ring])
			outs.append(ring)
			uv.append([(off + s / t, (v0 or 0.0) + q * 2 * math.pi * r / t / sides) for q in range(sides + 1)])
		self.patch(rows, uv, layer, outs, smooth=True, density=density)

	# --- assemblies ---------------------------------------------------------------------------

	def window(self, face, u0, u1, z0, z1, d, cols, rows, seed, vent=None, tilt=0.0, broken=0.16, gone=0.07, z_true=None):
		"""Steel sash with single panes. Bars are 3 cm, panes are separate and each sits a little differently."""
		broken *= 0.25 + 1.3 * rnd(seed, "heat") ** 1.6 # most panes held; some windows were a favourite target
		w, h = (u1 - u0) / cols, (z1 - z0) / rows
		pivot = None
		if vent:
			pivot = z0 + (vent[1] + vent[3]) / 2 * h
		def at(u, dd, z, moved=False):
			if moved:
				y, x = z - pivot, dd
				z, dd = pivot + y * math.cos(tilt) - x * math.sin(tilt), y * math.sin(tilt) + x * math.cos(tilt)
			return face.at(u, d + dd, z)
		in_vent = lambda c, r: vent and vent[0] <= c < vent[2] and vent[1] <= r < vent[3]
		for a, b in (((u0, 0, z0), (u0, 0, z1)), ((u1, 0, z1), (u1, 0, z0)), ((u0, 0, z1), (u1, 0, z1)), ((u1, 0, z0), (u0, 0, z0))):
			self.bar(at(*a), at(*b), 0.055, 0.05, face.n)
		for c in range(1, cols): # a bar is cut where the vent opens
			for r0, r1 in self._runs(rows, lambda r: not (vent and vent[0] < c < vent[2] and vent[1] <= r < vent[3])):
				self.bar(at(u0 + c * w, -0.004, z0 + r0 * h), at(u0 + c * w, -0.004, z0 + r1 * h), 0.026, 0.035, face.n)
		for r in range(1, rows):
			for c0, c1 in self._runs(cols, lambda c: not (vent and vent[1] < r < vent[3] and vent[0] <= c < vent[2])):
				self.bar(at(u0 + c0 * w, -0.007, z0 + r * h), at(u0 + c1 * w, -0.007, z0 + r * h), 0.024, 0.032, face.n)
		if vent:
			a, b = u0 + vent[0] * w, u0 + vent[2] * w
			lo, hi = z0 + vent[1] * h, z0 + vent[3] * h
			n = at(0, 1, pivot, True) - at(0, 0, pivot, True)
			for p, q in (((a, lo), (a, hi)), ((b, hi), (b, lo)), ((a, hi), (b, hi)), ((b, lo), (a, lo))):
				self.bar(at(p[0], 0.012, p[1], True), at(q[0], 0.012, q[1], True), 0.045, 0.035, n)
			for c in range(vent[0] + 1, vent[2]):
				self.bar(at(u0 + c * w, 0.006, lo, True), at(u0 + c * w, 0.006, hi, True), 0.024, 0.03, n)
			for r in range(vent[1] + 1, vent[3]):
				self.bar(at(a, 0.004, z0 + r * h, True), at(b, 0.004, z0 + r * h, True), 0.024, 0.03, n)
		for r in range(rows):
			for c in range(cols):
				moved = bool(in_vent(c, r))
				roll = rnd(seed, "pane", r, c)
				if roll < gone:
					continue
				a, b, lo, hi = u0 + c * w, u0 + (c + 1) * w, z0 + r * h, z0 + (r + 1) * h
				lean = [(rnd(seed, r, c, k) - 0.5) * 0.009 for k in range(3)]
				corner = lambda x, y: at(a + (b - a) * x, -0.016 + lean[0] * (x - .5) + lean[1] * (y - .5), lo + (hi - lo) * y, moved)
				spare = rnd(seed, r, c, "spare")
				if spare < 0.05: # a lost pane made good with whatever was at hand
					self._stopgap(corner, face.n, b - a, hi - lo, rnd(seed, r, c, "with"))
					continue
				dust = rnd(seed, r, c, "dust")
				# Three numbers glass.gdshader reads: lean, turn, and what kind of pane it is.
				self.pane = (rnd(seed, r, c, "lean"), rnd(seed, r, c, "turn"), rnd(seed, r, c, "kind"))
				if roll < gone + broken:
					self._shards(corner, face.n, f"{seed}{r}{c}", dust)
				else:
					ends = ((0, 0), (1, 0)), ((0, 1), (1, 1))
					self.patch([[corner(*p) for p in q] for q in ends], ends, SASH, face.n, density=0.35, surface=1, extra=dust)

	def _stopgap(self, corner, out, w, h, pick):
		"""Board or flat sheet cut to the size of one pane."""
		layer = TIMBER if pick < 0.6 else RUST
		t, off = TILE[layer], pick * 7.3
		old, self.tint = self.tint, 0.55 + 0.6 * (pick * 9.7 % 1.0)
		self.patch([[corner(0, 0), corner(1, 0)], [corner(0, 1), corner(1, 1)]],
			[[(off, off), (off + w / t, off)], [(off, off - h / t), (off + w / t, off - h / t)]], layer, out, density=0.35)
		self.tint = old

	def _runs(self, n, keep):
		runs, start = [], None
		for i in range(n + 1):
			ok = i < n and keep(i)
			if ok and start is None: start = i
			if not ok and start is not None:
				runs.append((start, i)); start = None
		return runs

	def _shards(self, corner, out, seed, dust):
		"""What is left of a broken pane: the square minus one hole, whose size, place and edge differ each time.
		Four ways to break: a small hole with cracks, a corner gone, a side gone, or only splinters left."""
		q = lambda *k: rnd(seed, *k)
		way = q("way")
		lean, turn = self.pane[:2]
		if way < 0.27: # the shader draws cracks from the same point
			x, y, size, rough = 0.25 + 0.5 * lean, 0.25 + 0.5 * turn, 0.07 + 0.20 * q("size"), 0.5
			self.pane = (lean, turn, 0.30)
		elif way < 0.52:
			x, y = 0.04 + 0.2 * q("x"), 0.04 + 0.2 * q("y")
			x, y = (x if q("sx") < 0.5 else 1 - x), (y if q("sy") < 0.4 else 1 - y)
			size, rough = 0.30 + 0.5 * q("size"), 0.35
		elif way < 0.78:
			x, y = 0.2 + 0.6 * q("x"), 0.06 + 0.16 * q("y")
			side = int(q("side") * 5)
			x, y = ((x, 1 - y), (x, 1 - y), (y, x), (1 - y, x), (x, y))[side]
			size, rough = 0.42 + 0.5 * q("size"), 0.4
		else:
			x, y, size, rough = 0.3 + 0.4 * q("x"), 0.3 + 0.4 * q("y"), 0.75, 0.3
		count = 9 + int(4 * q("count"))
		angles = [math.atan2(v - y, u - x) for u, v in ((0, 0), (1, 0), (1, 1), (0, 1))]
		angles += [(i + 0.75 * q("a", i)) / count * 2 * math.pi - math.pi for i in range(count)]
		rim, hole = [], []
		for i, a in enumerate(sorted(angles)):
			dx, dy = math.cos(a), math.sin(a)
			end = min((1 - x) / dx if dx > 1e-9 else -x / dx if dx < -1e-9 else 9, (1 - y) / dy if dy > 1e-9 else -y / dy if dy < -1e-9 else 9)
			far = size * (1 - rough + 2 * rough * q("r", i))
			if q("tooth", i) < 0.22: # a splinter that points inwards
				far *= 0.45
			if far > end * 0.9:
				far = end
			rim.append((x + dx * end, y + dy * end))
			hole.append((x + dx * far, y + dy * far))
		rows = rim + rim[:1], hole + hole[:1]
		self.patch([[corner(*p) for p in row] for row in rows], rows, SASH, out, density=0.35, surface=1, extra=dust)

	def interior(self, face, u0, u1, z0, z1, d, room=0.5):
		"""Card behind an opening; the shader draws a dark room with depth into it."""
		old, self.density = self.density, 0.12
		self.sheet(face, [[(u0, d, z0), (u1, d, z0)], [(u0, d, z1), (u1, d, z1)]], INTERIOR, extra=room)
		self.density = old

	def sill(self, face, u0, u1, d0, d1, z, height=0.11, layer=CONCRETE):
		n = max(2, int((u1 - u0) / 0.35))
		us = [u0 + (u1 - u0) * i / n for i in range(n + 1)]
		self.extrude(face, [(d0, z - height), (d1 - 0.02, z - height), (d1, z - height + 0.012), (d1, z - 0.03), (d1 - 0.012, z - 0.018), (d0, z + 0.012)],
			us, layer, v0=0.452, wobble=0.007, key=f"sill{u0}{z}")

	def corrugated(self, face, u0, z0, waves, height, d, seed, lift=0.03, turn=0.0):
		"""One sheet: real waves, bottom edge bent out at a corner."""
		per = 5
		n = waves * per
		zs = [0.0, 0.11, 0.34, height]
		corner = 1 if rnd(seed) < 0.5 else 0
		rows, uv = [], []
		su, sv = int(rnd(seed, "u") * 16) / 16.0, rnd(seed, "v")
		for z in zs:
			line, tl = [], []
			for i in range(n + 1):
				u = i / per * WAVE
				f = i / n
				side = f if corner else 1 - f
				bend = lift * max(0.0, 1 - z / 0.4) ** 2 * (0.15 + 0.85 * side ** 3)
				sag = 0.004 * math.sin(f * 7 + rnd(seed, "s") * 6) + 0.003 * math.sin(z * 5 + seed)
				wave = 0.0125 * math.cos(2 * math.pi * i / per)
				x, y = u + z * math.sin(turn), z * math.cos(turn) - u * math.sin(turn)
				line.append((u0 + x, d + wave + bend + sag, z0 + y))
				tl.append((su + (u + 0.0246) / 1.8, sv - z / 1.8))
			rows.append(line)
			uv.append(tl)
		old, self.tint = self.tint, 0.72 + 0.5 * rnd(seed, "tone")
		self.patch(face.grid(rows), uv, SHEET, face.n, smooth=True, extra=1.0 if rnd(seed, "old") < 0.2 else 0.0) # extra: rusted right through
		self.tint = old
		for z in (height - 0.12,): # bolts on the crests
			for w in range(1, waves, 3):
				x = u0 + w * WAVE + z * math.sin(turn)
				y = z0 + z * math.cos(turn) - w * WAVE * math.sin(turn)
				self.stud(face, x, d + 0.0125, y, 0.013, 0.008, 5)

	def stud(self, face, u, d, z, r, h, sides=6, layer=RUST, density=0.3):
		ring = [(math.cos(a), math.sin(a)) for a in np.linspace(0, 2 * math.pi, sides + 1)]
		rows = [[(u + x * r, d, z + y * r) for x, y in ring], [(u + x * r * 0.8, d + h, z + y * r * 0.8) for x, y in ring],
			[(u, d + h * 1.05, z)] * (sides + 1)]
		self.sheet(face, rows, layer, density=density)

	def shutter(self, face, u0, u1, z0, z1, d, seed):
		"""Rolled steel slats, dented by a lorry, one end out of its guide."""
		pitch = SLAT * 3.0
		n = int((z1 - z0) / pitch)
		cols = 5
		rows, uv = [], []
		for k in range(n + 1):
			tex = 0.4285 + (k % 8) * SLAT # the scan's slat rows
			for f, bulge in ((0.0, 0.0), (0.4, 0.013)):
				z = z1 - (k + f) * pitch
				if z < z0:
					break
				line, tl = [], []
				for c in range(cols + 1):
					x = c / cols
					dent = -0.075 * math.exp(-((x - 0.63) / 0.2) ** 2 - ((z - z0 - 0.62) / 0.38) ** 2)
					low = max(0.0, 1 - (z - z0) / 0.7)
					drop = -0.07 * low * low * x
					line.append((u0 + (u1 - u0) * x, d + bulge + dent + 0.03 * low * low * x, z + drop))
					tl.append(((u0 + (u1 - u0) * x) / 3.0 + (k // 8) * 0.31, tex + f * SLAT))
				rows.append(line)
				uv.append(tl)
		self.patch(face.grid(rows), uv, METAL, face.n)
		last = rows[-1]
		self.bar(face.at(last[0][0], d + 0.03, last[0][2] - 0.02), face.at(last[-1][0], d + 0.06, last[-1][2] - 0.02), 0.07, 0.04, face.n, METAL, 0.985)

	def coat(self, face, u0, u1, z0, z1, d0, thick, seed, tessellate, level=0.0, holes=(), flush="", hurt=(), rot=1.4, layer=PLASTER):
		"""Render as real layers: a rough base coat and a finish coat that let go at different places. Outlines are
		contours of a noise field. holes stay open (u0, u1, z0, z1); flush names straight edges (l r b t);
		hurt lists (u, z, radius, strength) where water or a knock took it off; rot is the loss along the ground."""
		step = 0.055
		nu, nz = int(round((u1 - u0) / step)) + 1, int(round((z1 - z0) / step)) + 1
		su, sz = (u1 - u0) / (nu - 1), (z1 - z0) / (nz - 1)
		yy, xx = np.mgrid[0:nz, 0:nu]
		px, pz = xx * su, yy * sz
		noise = sum(a * value_noise(px * f, pz * f, seed + i) for i, (f, a) in enumerate(((0.9, 1.0), (2.2, .5), (5.5, .30), (12., .22), (23., .16))))
		wild = 0.55 * (value_noise(px * 1.7, pz * 1.7, seed + 40) - 0.5) + 0.25 * (value_noise(px * 5.0, pz * 5.0, seed + 41) - 0.5)
		rim, tight = np.full(px.shape, 1.0), np.full(px.shape, 9.0)
		for side, dist in (("l", px), ("r", u1 - u0 - px), ("b", pz), ("t", z1 - z0 - pz)):
			if side in flush: tight = np.minimum(tight, dist / step + 0.03)
			elif side != "b": rim = np.minimum(rim, ((dist + wild * np.clip(dist / 0.3, 0.25, 1)) / 0.75).clip(-0.6, 1))
		for a, b, lo, hi in holes: # signed distance keeps the cut straight
			out = np.maximum.reduce([u0 + px - b, a - u0 - px, z0 + pz - hi, lo - z0 - pz])
			tight = np.minimum(tight, out / step)
		field = noise * 1.5 - 1.42 + rim * 0.9 - np.exp(-pz / 0.28) * rot * (z0 < 0.1) + level
		for u, z, r, s in hurt:
			field -= s * np.exp(-(((u0 + px - u) ** 2 + (z0 + pz - z) ** 2) / (r * r)))
		self._layer(face, np.minimum(field, tight), u0, z0, su, sz, d0, thick * 0.55, tessellate, layer, 0.78)
		skin = field - 0.30 - 0.35 * value_noise(px * 1.4, pz * 1.4, seed + 50)
		self._layer(face, np.minimum(skin, tight), u0, z0, su, sz, d0 + thick * 0.55, thick * 0.45, tessellate, layer, 1.0)

	def _layer(self, face, inner, u0, z0, su, sz, d0, thick, tessellate, layer, tone):
		field = np.zeros((inner.shape[0] + 2, inner.shape[1] + 2)) - 0.5
		field[1:-1, 1:-1] = inner
		loops = [thin(np.array([(u0 + (x - 1) * su, z0 + (y - 1) * sz) for x, y in l]), 0.005) for l in contour(field)]
		loops = [l for l in loops if len(l) >= 4]
		area = lambda l: 0.5 * np.sum(l[:, 0] * np.roll(l[:, 1], -1) - np.roll(l[:, 0], -1) * l[:, 1])
		holes = [l for l in loops if area(l) < -0.008]
		old, self.tint = self.tint, self.tint * tone
		for o in [l for l in loops if area(l) > 0.03]:
			mine = [o] + [h for h in holes if inside(h[0], o)]
			rings = [shrink(l, min(0.008, thick * 0.5)) for l in mine]
			self.poly(face, np.concatenate(rings), tessellate(rings), d0 + thick, layer)
			for l, r in zip(mine, rings):
				m = len(l)
				rows = [[(r[i % m][0], d0 + thick, r[i % m][1]) for i in range(m + 1)], [(l[i % m][0], d0 + thick * 0.5, l[i % m][1]) for i in range(m + 1)],
					[(l[i % m][0], d0 - 0.004, l[i % m][1]) for i in range(m + 1)]]
				s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.roll(l, -1, 0) - l, axis=1))]) / TILE[layer]
				flat = np.array([l[i % m] - r[i % m] for i in range(m + 1)])
				side = face.r * flat[:, :1] * 80 + np.array([0, 0, 1.0]) * flat[:, 1:] * 80 + face.n * 0.35
				self.patch(face.grid(rows), [[(q, 0.28 + k * 0.012) for q in s] for k in range(3)], layer, np.array([side] * 3), density=0.5, extra=1.0)
		self.tint = old

def value_noise(x, y, seed):
	x, y = np.asarray(x, float), np.asarray(y, float)
	xi, yi = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
	fx, fy = x - xi, y - yi
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	def h(a, b):
		n = (a * 374761393 + b * 668265263 + int(seed) * 1442695041) & 0xFFFFFFFF
		n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
		return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0
	return (h(xi, yi) * (1 - fx) + h(xi + 1, yi) * fx) * (1 - fy) + (h(xi, yi + 1) * (1 - fx) + h(xi + 1, yi + 1) * fx) * fy


def contour(f):
	"""Marching squares at zero; loops run counter-clockwise round the solid."""
	links = {}
	ny, nx = f.shape
	def cross(a, b):
		(x0, y0), (x1, y1) = a, b
		v0, v1 = f[y0, x0], f[y1, x1]
		t = min(max(v0 / (v0 - v1), 0.06), 0.94)
		return ((x0, y0, x1, y1) if (x0, y0) < (x1, y1) else (x1, y1, x0, y0)), (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t)
	spot = {}
	for y in range(ny - 1):
		for x in range(nx - 1):
			c = [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)]
			s = [f[q[1], q[0]] > 0 for q in c]
			if all(s) or not any(s):
				continue
			enter, leave = [], []
			for i in range(4):
				a, b = c[i], c[(i + 1) % 4]
				if s[i] != s[(i + 1) % 4]:
					k, p = cross(a, b)
					spot[k] = p
					(leave if s[i] else enter).append(k)
			for a, b in zip(leave, enter if len(enter) == 1 else enter[::-1]):
				links[a] = b
	loops = []
	while links:
		k, nxt = links.popitem()
		loop = [k]
		while nxt != k and nxt in links:
			loop.append(nxt)
			nxt = links.pop(nxt)
		loops.append([spot[q] for q in loop])
	return loops


def inside(p, loop):
	odd = False
	for (x0, y0), (x1, y1) in zip(loop, np.roll(loop, -1, 0)):
		if (y0 > p[1]) != (y1 > p[1]) and p[0] < (x1 - x0) * (p[1] - y0) / (y1 - y0) + x0:
			odd = not odd
	return odd


def shrink(loop, by):
	t = np.roll(loop, -1, 0) - np.roll(loop, 1, 0)
	n = np.stack([-t[:, 1], t[:, 0]], 1)
	return loop + n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6) * by


def thin(loop, tolerance):
	"""Closed Douglas-Peucker."""
	n = len(loop)
	if n < 6:
		return loop
	far = int(np.argmax(np.linalg.norm(loop - loop[0], axis=1)))
	def run(a, b):
		if b - a < 2: return [a]
		p, q = loop[a], loop[b % n]
		d = q - p
		l = max(np.linalg.norm(d), 1e-9)
		pts = loop[a + 1:b]
		off = np.abs(d[0] * (pts[:, 1] - p[1]) - d[1] * (pts[:, 0] - p[0])) / l
		i = int(np.argmax(off))
		return [a] if off[i] < tolerance else run(a, a + 1 + i) + run(a + 1 + i, b)
	return loop[run(0, far) + run(far, n)]
