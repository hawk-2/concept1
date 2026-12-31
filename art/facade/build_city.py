"""Builds, weathers, bakes and exports one shell (or a sheet of loose parts).
blender -b --factory-startup -P art/facade/build_city.py -- <shell> <map folder> <mesh folder> [samples] [nobake] [mesh]
Maps are PNG; meshes are raw files that make_meshes.gd turns into Godot meshes with levels of detail."""
import importlib
import json
import math
import os
import sys
import time

import bpy
import numpy as np
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import parts
from facade_kit import *

ARGS = sys.argv[sys.argv.index("--") + 1:]
NAME, OUT, MESHES = ARGS[0], os.path.abspath(ARGS[1]), os.path.abspath(ARGS[2])
SAMPLES = int(ARGS[3]) if len(ARGS) > 3 else 48
shell = importlib.import_module(NAME)
MAP = 2048 # width; the height follows from the texel density, so every shell is equally sharp
TALL = 2048
PPM = getattr(shell, "PPM", 84.0)
PAD = 3
S = parts.SHELL


def tessellate(rings):
	return tessellate_polygon([[Vector((x, y, 0)) for x, y in r] for r in rings])


def lengths(p):
	across = np.linalg.norm(np.diff(p, axis=1), axis=2)
	down = np.linalg.norm(np.diff(p, axis=0), axis=2)
	s = np.concatenate([[0], np.cumsum(across.mean(0))])
	t = np.concatenate([[0], np.cumsum(down.mean(1))])
	return s, t


def pack(charts):
	global TALL
	for c in charts:
		c["s"], c["t"] = lengths(c["p"])
	charts = [c for c in charts if "pin" not in c]
	size = []
	for c in charts:
		k = min(PPM * c["dens"], (MAP - 2 * PAD) / max(c["s"][-1], c["t"][-1]) * 0.999)
		size.append((max(2, math.ceil(c["s"][-1] * k)), max(2, math.ceil(c["t"][-1] * k))))
	turn = [h > w for w, h in size] # lay long charts flat
	dims = [(h, w) if q else (w, h) for (w, h), q in zip(size, turn)]
	x = y = shelf = 0
	for i in sorted(range(len(charts)), key=lambda i: (-dims[i][1], -dims[i][0])):
		w, h = dims[i][0] + PAD * 2, dims[i][1] + PAD * 2
		if x + w > MAP:
			x, y, shelf = 0, y + shelf, 0
		charts[i].update(size=size[i], turn=turn[i], spot=(x + PAD, y + PAD))
		x += w
		shelf = max(shelf, h)
	TALL = int(math.ceil((y + shelf) / 64) * 64)
	print(f"map {MAP} x {TALL}, {len(charts)} charts")


def map_uv(c, a, b):
	"""Chart fraction to map uv (v from the top)."""
	w, h = c["size"]
	x, y = 0.5 + a * (w - 1), 0.5 + b * (h - 1)
	if c["turn"]:
		x, y = y, x
	return (c["spot"][0] + x) / MAP, (c["spot"][1] + y) / TALL


# --- mesh -------------------------------------------------------------------------------------

SHELL_MAT, GLASS_MAT, ROOM_MAT, GROUND_MAT = range(4)
FAR = (0.012, 0.030, 0.060) # what each coarser level may be off by, metres


class Mesh:
	"""Vertices of one exported mesh, its triangles per surface and level, and its shadow caster."""
	def __init__(self):
		self.v, self.n, self.t1, self.t2, self.c = [], [], [], [], []
		self.tris = {s: [[] for _ in range(len(FAR) + 1)] for s in (0, 1, 2)}
		self.mat, self.shadow = [], []

	def vertex(self, p, n, a, b, c):
		self.v.append(p); self.n.append(n); self.t1.append(a); self.t2.append(b); self.c.append(c)
		return len(self.v) - 1


def keep_rows(p, tolerance):
	"""Rows of a grid that matter: the others lie on the line between their neighbours."""
	m = len(p)
	if m < 3:
		return list(range(m))
	rows, a = [0], 0
	while a < m - 1:
		b = m - 1
		while b > a + 1:
			d = p[b] - p[a]
			l2 = np.maximum((d * d).sum(-1), 1e-12)
			mid = p[a + 1:b] - p[a]
			t = np.clip((mid * d).sum(-1) / l2, 0, 1)
			if np.linalg.norm(mid - d * t[..., None], axis=-1).max() <= tolerance:
				break
			b = a + 1 + (b - a - 1) // 2 if b - a > 8 else b - 1
		rows.append(b)
		a = b
	return rows


def level_of(c):
	"""Coarsest level a chart is still drawn in."""
	if c["far"] is not None:
		return c["far"]
	long, slim = max(c["s"][-1], c["t"][-1]), min(c["s"][-1], c["t"][-1])
	if long < 0.09: return 0
	if long < 0.20 or (slim < 0.03 and long < 0.6): return 1
	if long < 0.30 and c["surf"] != GLASS or slim < 0.02: return 2
	return 3


def pins(charts):
	"""Plants borrow the light of the silt they stand in."""
	silt = [c for c in charts if "run" in c]
	for c in charts:
		if "pin" not in c:
			continue
		name, u = c["pin"]
		best = min(silt, key=lambda s: 0 if s["run"][0] == name and s["run"][1] <= u <= s["run"][2] else 1 + abs(s["run"][1] - u) + 9 * (s["run"][0] != name), default=None)
		if best is None:
			c["at"] = (0.5 / MAP, 0.5 / TALL)
			continue
		a = min(max((u - best["run"][1]) / (best["run"][2] - best["run"][1]), 0.02), 0.98)
		c["at"] = map_uv(best, a, 0.35)
	return charts


def add_chart(out, c):
	code, gl, room = (c["layer"] + 0.5) / 16.0, c["surf"] == GLASS, c["layer"] == INTERIOR
	surf = 1 if gl else 2 if c["surf"] == GROUND else 0
	mat = GLASS_MAT if gl else ROOM_MAT if room else GROUND_MAT if surf == 2 else SHELL_MAT
	shade = lambda i: (*c["pane"], c["extra"]) if gl else (code, c["tint"] / 2.0, 0.0, c["fade"][i] if "fade" in c else c["extra"])
	levels = level_of(c)
	casts = surf == 0 and max(c["s"][-1], c["t"][-1]) > 0.45 and min(c["s"][-1], c["t"][-1]) > 0.045
	if c["tris"]:
		pts, frac, uv, tris = c["tris"]
		n = c["out"][0, 0] / np.linalg.norm(c["out"][0, 0])
		ids = [out.vertex(p, n, t, map_uv(c, *f), shade(0)) for p, t, f in zip(pts, uv, frac)]
		for t in tris:
			g = np.cross(pts[t[1]] - pts[t[0]], pts[t[2]] - pts[t[0]])
			if np.linalg.norm(g) < 1e-10: continue
			t = [ids[q] for q in (t if g @ n > 0 else t[::-1])]
			for level in range(levels + 1): out.tris[surf][level].append(t)
			out.mat.append((t, mat))
			if casts: out.shadow.append(t)
		return
	p, uv, away = c["p"], c["uv"], c["out"]
	m, n = p.shape[:2]
	if "pin" in c:
		light = lambda a: c["at"]
	else:
		s, t = c["s"] / max(c["s"][-1], 1e-9), c["t"] / max(c["t"][-1], 1e-9)
		light = lambda a: map_uv(c, s[a[1]], t[a[0]])
	soft = None
	if c["smooth"]:
		du = np.gradient(p, axis=1)
		if np.allclose(p[:, 0], p[:, -1], atol=1e-6): # closed tube
			du[:, 0] = du[:, -1] = p[:, 1] - p[:, -2]
		soft = np.cross(du, np.gradient(p, axis=0))
		soft /= np.maximum(np.linalg.norm(soft, axis=2, keepdims=True), 1e-9)
		soft *= np.where((soft * away).sum(2, keepdims=True) < 0, -1, 1)
	at, shared = {}, {} # (cell, corner) -> vertex; smooth grids share theirs
	def corner_vertex(cell, a, normal):
		if soft is not None:
			if a not in shared: shared[a] = out.vertex(p[a], soft[a], uv[a], light(a), shade(a[0]))
			at[cell, a] = shared[a]
		else:
			at[cell, a] = out.vertex(p[a], normal, uv[a], light(a), shade(a[0]))
	def emit(cells, level_list, shadow, first=False):
		"""cells: (i0, i1, j0, j1) in grid lines."""
		for i0, i1, j0, j1 in cells:
			ring = [(i0, j0), (i0, j1), (i1, j1), (i1, j0)]
			q = np.array([p[a] for a in ring])
			if np.linalg.norm(q[2] - q[3]) < 1e-6: ring, q = ring[:3], q[:3]
			elif np.linalg.norm(q[0] - q[1]) < 1e-6: ring, q = ring[1:], q[1:]
			g = np.cross(q[1] - q[0], q[2] - q[0]) + (np.cross(q[2] - q[0], q[-1] - q[0]) if len(ring) == 4 else 0)
			size = np.linalg.norm(g)
			if size < 1e-10: continue
			if g @ sum(away[a] for a in ring) < 0: ring, g = ring[::-1], -g
			if first:
				for a in ring: corner_vertex((i0, j0), a, g / size)
				ids = [at[(i0, j0), a] for a in ring]
			else: # reuse the full level's vertices nearest to each corner
				ids = []
				for i, j in ring:
					near = [(ci, cj) for ci in (i - 1, i) for cj in (j - 1, j) if ((ci, cj), (i, j)) in at]
					near.sort(key=lambda k: (not (i0 <= k[0] < i1), not (j0 <= k[1] < j1)))
					if not near: break
					ids.append(at[near[0], (i, j)])
				if len(ids) < len(ring): continue
			for k in range(1, len(ids) - 1):
				tri = [ids[0], ids[k], ids[k + 1]]
				for level in level_list: out.tris[surf][level].append(tri)
				if first: out.mat.append((tri, mat))
				if shadow: out.shadow.append(tri)
	pairs = lambda r: list(zip(r, r[1:]))
	emit([(i, i + 1, j, j + 1) for i in range(m - 1) for j in range(n - 1)], [0], False, True)
	for level in range(1, levels + 1):
		rows, cols = keep_rows(p, FAR[level - 1]), keep_rows(p.transpose(1, 0, 2), FAR[level - 1])
		if "core" in c and level >= 2: rows = list(c["core"])
		emit([(a, b, x, y) for a, b in pairs(rows) for x, y in pairs(cols)], [level], casts and level == min(levels, 2))


def make_meshes(charts, count):
	out = [Mesh() for _ in range(count)]
	for c in pins(charts):
		add_chart(out[c["part"]], c)
	return out


def blender_object(mesh, offset, name):
	v = np.array(mesh.v) + offset
	me = bpy.data.meshes.new(name)
	me.from_pydata(v.tolist(), [], [t for t, _ in mesh.mat])
	layer = me.uv_layers.new(name="Light")
	uv = np.array(mesh.t2, np.float32)[np.array([t for t, _ in mesh.mat]).ravel()]
	uv[:, 1] = 1 - uv[:, 1]
	layer.data.foreach_set("uv", uv.ravel())
	me.polygons.foreach_set("material_index", [m for _, m in mesh.mat])
	normals = np.array(mesh.n)[np.array([t for t, _ in mesh.mat]).ravel()]
	me.polygons.foreach_set("use_smooth", [True] * len(mesh.mat))
	me.normals_split_custom_set(normals.tolist())
	obj = bpy.data.objects.new(name, me)
	bpy.context.collection.objects.link(obj)
	return obj


def write(mesh, name):
	"""Header line of JSON, then float and index blocks. Godot axes, clockwise fronts, shared vertices merged."""
	v = np.array(mesh.v, np.float32)
	turn = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)
	pos, nor = turn(v), turn(np.array(mesh.n, np.float32))
	t1, t2, col = (np.array(a, np.float32) for a in (mesh.t1, mesh.t2, mesh.c))
	head, blob = dict(surfaces=[]), []
	def put(a, kind):
		a = np.ascontiguousarray(a, kind)
		blob.append(a.tobytes())
		return int(a.size)
	for s, label in enumerate(("shell", "glass", "ground")):
		levels = mesh.tris[s]
		if not levels[0]: continue
		used = np.array(levels[0], np.int64)
		ids = np.unique(used)
		key = np.concatenate([np.round(pos[ids], 4), np.round(nor[ids], 3), np.round(t1[ids], 5), np.round(t2[ids], 6), np.round(col[ids], 3)], 1)
		_, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
		remap = np.full(len(pos), -1, np.int64)
		remap[ids] = back.ravel()
		pick = ids[first]
		entry = dict(name=label, vertices=len(pick), lods=[])
		for a, k in ((pos, "<f4"), (nor, "<f4"), (t1, "<f4"), (t2, "<f4"), (col, "<f4")): put(a[pick], k)
		for level, tris in enumerate(levels):
			q = remap[np.array(tris, np.int64).reshape(-1, 3)][:, ::-1] if tris else np.zeros((0, 3), np.int64)
			q = q[(q[:, 0] != q[:, 1]) & (q[:, 1] != q[:, 2]) & (q[:, 0] != q[:, 2])] if len(q) else q
			entry["lods"].append(put(q, "<i4"))
		head["surfaces"].append(entry)
	tri = np.array(mesh.shadow, np.int64).reshape(-1, 3)
	ids, back = np.unique(np.round(pos[tri.ravel()], 3), axis=0, return_inverse=True) if len(tri) else (np.zeros((0, 3)), np.zeros(0))
	head["shadow"] = [put(ids, "<f4"), put(back.reshape(-1, 3)[:, ::-1], "<i4")]
	with open(os.path.join(MESHES, name + ".mesh"), "wb") as f:
		f.write((json.dumps(head) + "\n").encode())
		for b in blob: f.write(b)
	print(name, {e["name"]: [n // 3 for n in e["lods"]] + [e["vertices"]] for e in head["surfaces"]}, "shadow", len(tri))


def check(mesh, height):
	"""Nothing below the roof line may pass 0.15 m, apart from flat things on the pavement."""
	v = np.array(mesh.v)
	low = v[(v[:, 2] < height) & (v[:, 2] > 0.09)]
	flat = v[v[:, 2] <= 0.09]
	reach = np.abs(low[:, :2]).max(1) - 4
	print(f"furthest out {reach.max():.3f} m at {low[reach.argmax()].round(2)}; on the pavement {np.abs(flat[:, :2]).max() - 4:.3f}; top {v[:, 2].max():.2f}")


# --- weathering -------------------------------------------------------------------------------

def fbm(x, y, seed, octaves=4):
	total, weight = 0.0, 0.0
	for i in range(octaves):
		total = total + value_noise(x * 2 ** i, y * 2 ** i, seed + i * 17) * 0.55 ** i
		weight += 0.55 ** i
	return total / weight


def step(a, b, x):
	t = np.clip((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)


TINTS = {"dirt": np.array([0.30, 0.285, 0.27]), "rust": np.array([0.62, 0.36, 0.22]), "lime": np.array([1.5, 1.5, 1.46])}


def weather(p, tag, layer):
	"""Colour multiplier (RGB), damp and old paint for a chart's texels. Every mark has a source."""
	shape = p.shape[:2]
	mul = np.ones(shape + (3,))
	damp, paint = np.zeros(shape), np.zeros(shape)
	z = p[..., 2]
	if tag == "skirt":
		return mul * (0.8 + 0.3 * fbm(p[..., 0] * 2, p[..., 1] * 2, 61))[..., None], damp + 0.2, paint
	if tag == "loose": # props and later additions: dirt from below, washed top, rust runs come from the scan
		x, y = p[..., 0] + p[..., 1] * 0.7, p[..., 0] * 0.6 - p[..., 1]
		mul *= (0.74 + 0.42 * fbm(x * 1.3, z * 1.1 + y * 0.8, 131))[..., None]
		run = step(0.5, 0.8, value_noise(x * 14.0, z * 0.5, 132) * 0.6 + value_noise(x * 5.0, z * 0.3, 133) * 0.4)
		mul *= 1 - run[..., None] * np.array([0.36, 0.38, 0.40])
		low = step(0.05, 0.0, z - 0.25 * fbm(x * 2.0, y * 2.0, 134))
		mul *= 1 - low[..., None] * np.array([0.30, 0.32, 0.36])
		return mul, damp + 0.4 * low, paint
	if tag == "roof" or tag not in parts.FACES:
		x, y, h = p[..., 0], p[..., 1], S["height"]
		n = S["seed"]
		mul *= (0.66 + 0.4 * fbm(x * 0.5, y * 0.5, 71 + n))[..., None]
		if tag == "roof": # water stands in the low places and leaves rings of silt; dirt gathers along the parapets
			low = fbm(x * 0.33, y * 0.33, 88 + n)
			damp = 0.8 * step(0.45, 0.72, low + 0.10 * (fbm(x * 4.0, y * 4.0, 77 + n) - 0.5)) * (z < h + 0.03)
			ring = step(0.47, 0.51, low) * step(0.54, 0.515, low) * fbm(x * 3.0, y * 3.0, 99 + n) * (z < h + 0.03)
			mul *= 1 + ring[..., None] * np.array([0.30, 0.27, 0.22])
			edge = step(3.0, 3.8, np.maximum(np.abs(x), np.abs(y))) * fbm(x * 2.5, y * 2.5, 95 + n)
			mul *= 1 - edge[..., None] * np.array([0.30, 0.25, 0.38])
			damp = np.maximum(damp, edge * 0.8 * (z < h + 0.12))
		return mul, damp, paint
	f = parts.FACES[tag]
	q = p - f.o
	u, d = q @ f.r, q @ f.n
	seed = {"front": 100, "side": 200, "rear": 300, "west": 400}[tag] + S["seed"] * 1000
	height = S["height"]
	masonry = layer in (BRICK, COMMON, PALE, PLASTER, CONCRETE, CAST)
	# Large, calm differences only.
	mul *= (0.90 + 0.2 * fbm(u * 0.35, z * 0.28, seed, 3))[..., None]
	# Rain cannot reach under the cornice and the bay heads, so soot stays there; piers are washed.
	fine = fbm(u * 5.0, z * 1.1, seed + 3)
	top, reach, strength = S["soot"].get(tag, (height - 0.05, 0.4, 0.45))
	soot = np.exp(-np.clip(top - z, 0, None) / reach) * strength * (1 - 0.7 * step(top + 0.01, top + 0.04, z)) # rain washes what stands above
	if tag in S["bays"]:
		head_z, edge = S["bays"][tag]
		back = step(edge, edge - 0.07, d)
		soot = np.maximum(soot, back * (0.10 + 0.42 * np.exp(-np.clip(head_z - z, 0, None) / 0.8)))
	soot = np.clip(soot * (0.55 + 0.9 * fine), 0, 0.85) * (1.0 if masonry else 0.4)
	mul *= 1 - soot[..., None] * (1 - np.array([0.33, 0.32, 0.32]))
	if layer == CONCRETE: # old concrete is blotched and black in its pores
		mul *= (0.70 + 0.34 * step(0.3, 0.7, fbm(u * 9.0, z * 16.0, seed + 21) * 0.6 + fbm(u * 26.0, z * 3.0, seed + 22, 2) * 0.4))[..., None]
	if layer == CAST: # wide washes from the top edge, black where the water ran longest, pale between
		lane = value_noise(u * 2.3, z * 0.05, seed + 31) * 0.6 + value_noise(u * 8.0, z * 0.12, seed + 32) * 0.4
		depth = height * (0.12 + 0.75 * value_noise(u * 3.1, z * 0.0, seed + 33) ** 2)
		wash = step(0.42, 0.78, lane) * np.exp(-(np.clip(height - z, 0, None) / depth) ** 1.6)
		wash *= 0.45 + 1.0 * value_noise(u * 42.0, z * 0.22, seed + 36)
		wash = np.clip(wash, 0, 1)
		mul *= 1 - wash[..., None] * np.array([0.50, 0.50, 0.51]) * (1 - 0.45 * step(height - 0.5, height - 0.1, z))[..., None]
		mul *= (0.84 + 0.30 * step(0.3, 0.7, fbm(u * 0.9, z * 0.7, seed + 34)))[..., None] * np.array([1.0, 0.99, 0.965])
		mul *= (0.90 + 0.2 * fbm(u * 13.0, z * 13.0, seed + 35, 3))[..., None]
	if layer == PLASTER:
		coat = next((c for c in S["coats"] if c["face"] == tag), dict(face=tag, seed=seed + 900))
		mul *= render_history(u, z, coat)[..., None] * np.array([1.0, 0.985, 0.95])
	# Runs below a source: narrow threads of different length, fading as they fall.
	thread = value_noise(u * 34.0, z * 0.5, seed + 5) * 0.6 + value_noise(u * 11.0, z * 0.35, seed + 6) * 0.6
	reach = value_noise(u * 17.0, z * 0.0, seed + 7)
	low_u, high_u, low_z = u.min(), u.max(), z.min()
	for face, u0, u1, top, length, strength, kind in parts.STAINS:
		if face != tag or strength <= 0 or u1 + 0.06 < low_u or u0 - 0.06 > high_u or top + 0.01 < low_z:
			continue
		edge = step(u0 - 0.05, u0 + 0.03, u) * step(u1 + 0.05, u1 - 0.03, u)
		fall = np.clip(top - z, 0, None)
		run = edge * (z < top + 0.01) * np.exp(-(fall / (length * (0.45 + 1.1 * reach))) ** 1.4)
		run *= step(0.30, 0.85, thread + 0.25 * np.exp(-fall / 0.12)) * strength
		if d.size and kind != "lime": # runs stay on the surface they started on, weaker further back
			run *= np.where(d < -0.2, 0.45, 1.0)
		if kind == "dirt" and layer in (CONCRETE, CAST): run *= 0.6
		if kind == "rust": run *= {CONCRETE: 0.45, SHEET: 0.0}.get(layer, 1.0)
		mul *= 1 - run[..., None] * (1 - TINTS[kind])
	# Rising damp and splash at the base; salt line at its upper edge.
	line = 0.34 + 0.42 * fbm(u * 0.8, 0 * z, seed + 9, 3) + 0.12 * (fine - 0.5)
	for face, at, width, more in S["wet"]:
		if face == tag: line = line + more * np.exp(-((u - at) / width) ** 2)
	low = step(line + 0.10, line - 0.22, z)
	mul *= 1 - low[..., None] * (1 - np.array([0.86, 0.85, 0.80])) # dark enough to read as wet, never a black band
	if masonry:
		salt = np.exp(-((z - line - 0.10) / 0.09) ** 2) * step(0.45, 0.75, fbm(u * 2.6, z * 2.6, seed + 11))
		mul *= 1 + salt[..., None] * np.array([0.55, 0.55, 0.52])
	damp = low * 0.75 + step(0.12, 0.0, z) * 0.25
	if tag in ("side", "rear"): damp = np.clip(damp * 1.2, 0, 1)
	# Old paint and whitewash, long weathered.
	if layer in (BRICK, COMMON, PALE, CAST):
		for i, (face, u0, u1, z0, za, zb, strength) in enumerate(S["paint"]):
			if face != tag: continue
			head_z = za + (zb - za) * np.clip((u - u0) / (u1 - u0), 0, 1)
			ragged = 0.02 * (fbm(u * 6, z * 6, 520 + i, 2) - 0.5)
			area = step(z0 - 0.01, z0 + 0.01, z + ragged) * step(head_z + 0.01, head_z - 0.01, z + ragged) * step(u0 - 0.01, u0 + 0.01, u + ragged) * step(u1 + 0.01, u1 - 0.01, u + ragged)
			worn = 1.05 - 0.5 * step(0.35, 0.75, fbm(u * 1.1, z * 1.6, 501 + i * 9)) - 0.25 * step(6.0, 8.0, u) - 0.55 * low
			paint = np.maximum(paint, area * np.clip(worn, 0, 1) * strength)
	mul = np.maximum(mul, 0.36 + 0.10 * fine[..., None]) # soot is never a black hole
	return mul, damp, paint


def render_history(u, z, coat):
	"""The render coat: a repair feathered into it, tide marks of old damp, cracks that start at fixings and corners of openings."""
	n = coat["seed"]
	tone = 0.80 + 0.36 * step(0.28, 0.72, fbm(u * 1.3, z * 0.9, n))
	tone *= 0.93 + 0.14 * fbm(u * 14.0, z * 14.0, n + 30, 3)
	for i, high in enumerate((0.75, 1.15, 1.9)): # each wet winter left its line
		line = high * coat.get("tide", 1.0) + 0.42 * (fbm(u * 0.9 + i * 5, 0 * z, n + 40 + i, 4) - 0.5) * 2 + 0.05 * (fbm(u * 9, 0 * z, n + 44, 3) - 0.5)
		tone *= 1 - (0.17 - 0.03 * i) * np.exp(-np.clip(line - z, 0, None) / 0.05) * step(line + 0.014, line - 0.014, z) * step(0.35, 0.6, fbm(u * 1.7, 0 * z, n + 50 + i, 2))
		tone *= 1 - 0.07 * step(line + 0.02, line - 0.02, z)
	if "patch" in coat:
		a, b, lo, hi = coat["patch"]
		# Thrown on by hand and feathered out: no straight side, no edge, and weathered like the rest.
		x = (u - (a + b) / 2) / (b - a) * 2 + 1.1 * (fbm(u * 1.6, z * 1.6, n + 60, 4) - 0.5)
		y = (z - (lo + hi) / 2) / (hi - lo) * 2 + 1.1 * (fbm(u * 1.6, z * 1.6, n + 61, 4) - 0.5)
		tone *= 1 + 0.10 * step(1.25, 0.35, np.hypot(x, y)) * (0.55 + 0.9 * fbm(u * 3.0, z * 3.0, n + 62, 3))
	for i, (x, y, angle, length) in enumerate(coat.get("cracks", ())):
		if x + length < u.min() or x - length > u.max(): continue
		for k in range(int(length / 0.06)):
			angle += (rnd("crack", i, k) - 0.5) * 2.3 if k % 3 else 0.0
			angle += (-1.4 - angle) * 0.10
			nx, ny = x + math.cos(angle) * 0.06, y + math.sin(angle) * 0.06
			t = np.clip(((u - x) * (nx - x) + (z - y) * (ny - y)) / 0.0036, 0, 1)
			far = np.hypot(u - x - t * (nx - x), z - y - t * (ny - y))
			tone *= 1 - (0.20 + 0.32 * rnd("open", i, k // 2)) * np.exp(-(far / 0.0065) ** 2) * (1 - 0.8 * k * 0.06 / length)
			x, y = nx, ny
	return tone


def paint_maps(charts):
	"""Weather map: rgb multiplier / 2, a damp. Paint travels in the light map's alpha."""
	sheet = np.zeros((TALL, MAP, 4), np.float32)
	sheet[..., :3] = 0.45
	paint = np.zeros((TALL, MAP), np.float32)
	for c in charts:
		if "pin" in c: continue
		w, h = c["size"]
		# Texel rows and columns, padding included, back to chart fractions.
		a = np.clip((np.arange(-PAD, w + PAD)) / max(w - 1, 1), 0, 1)
		b = np.clip((np.arange(-PAD, h + PAD)) / max(h - 1, 1), 0, 1)
		s, t = c["s"] / max(c["s"][-1], 1e-9), c["t"] / max(c["t"][-1], 1e-9)
		p = c["p"]
		j = np.clip(np.searchsorted(s, a, "right") - 1, 0, len(s) - 2)
		i = np.clip(np.searchsorted(t, b, "right") - 1, 0, len(t) - 2)
		fa = np.clip((a - s[j]) / np.maximum(s[j + 1] - s[j], 1e-9), 0, 1)[None, :, None]
		fb = np.clip((b - t[i]) / np.maximum(t[i + 1] - t[i], 1e-9), 0, 1)[:, None, None]
		I, J = np.ix_(i, j)
		pos = (p[I, J] * (1 - fa) + p[I, J + 1] * fa) * (1 - fb) + (p[I + 1, J] * (1 - fa) + p[I + 1, J + 1] * fa) * fb
		mul, damp, old = weather(pos, c["tag"], c["layer"])
		tile = np.concatenate([np.clip(mul / 2, 0, 1), damp[..., None]], 2)
		if c["turn"]:
			tile, old = tile.transpose(1, 0, 2), old.T
		x, y = c["spot"][0] - PAD, c["spot"][1] - PAD
		sheet[y:y + tile.shape[0], x:x + tile.shape[1]] = tile
		paint[y:y + tile.shape[0], x:x + tile.shape[1]] = old
	return sheet, paint


def save(name, data):
	h, w = data.shape[:2]
	image = bpy.data.images.new(name, w, h, alpha=True)
	image.colorspace_settings.name = "Non-Color"
	image.alpha_mode = "CHANNEL_PACKED"
	image.pixels.foreach_set(data[::-1].astype(np.float32).ravel())
	image.filepath_raw = os.path.join(OUT, name)
	image.file_format = "PNG"
	image.save()


def soften(light, charts):
	"""Takes the grain out of the bake inside each chart, never across a chart border."""
	kernel = np.array([0.06, 0.24, 0.40, 0.24, 0.06])
	for c in charts:
		if "pin" in c: continue
		w, h = c["size"][::-1] if c["turn"] else c["size"]
		x0, y0 = int(c["spot"][0] / 2), int(c["spot"][1] / 2)
		x1, y1 = int((c["spot"][0] + w) / 2) + 1, int((c["spot"][1] + h) / 2) + 1
		part = light[y0:y1, x0:x1]
		for axis in (0, 1):
			if part.shape[axis] < 5: continue
			wide = np.pad(part, [(2, 2) if q == axis else (0, 0) for q in range(3)], mode="edge")
			part = sum(g * np.take(wide, range(i, i + part.shape[axis]), axis=axis) for i, g in enumerate(kernel))
		light[y0:y1, x0:x1] = part
	return light


# --- light ------------------------------------------------------------------------------------

def stand_in(size, at, albedo):
	bpy.ops.mesh.primitive_cube_add(size=1, location=at)
	bpy.context.object.scale = size
	m = bpy.data.materials.new("stand_in")
	m.use_nodes = True
	m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*albedo, 1)
	m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1
	bpy.context.object.data.materials.append(m)


def street():
	"""The usual street: 4 m wide, neighbours of middling height."""
	stand_in((90, 90, 0.2), (0, 0, -0.1), (0.17, 0.155, 0.14))
	for x in (-12, 0, 12):
		for y in (-12, 0, 12):
			if x or y:
				h = 4.5 + ((x * 7 + y * 3) % 5) * 0.5
				stand_in((8, 8, h), (x, y, h / 2), (0.26, 0.22, 0.19))


def bake(objects):
	"""Sky and bounce light only, so a building can be turned any way under the game's sun."""
	scene = bpy.context.scene
	scene.render.engine = "CYCLES"
	scene.cycles.device = "CPU"
	scene.cycles.samples = SAMPLES
	scene.cycles.max_bounces = 3
	scene.cycles.diffuse_bounces = 3
	scene.cycles.use_denoising = False
	scene.render.threads_mode = "FIXED"
	scene.render.threads = 8
	w, h = MAP // 2, TALL // 2
	image = bpy.data.images.new("light", w, h, float_buffer=True)
	image.colorspace_settings.name = "Non-Color"
	for name, albedo in (("wall", 0.30), ("glass", 0.10), ("interior", 0.02), ("ground", 0.20)):
		m = bpy.data.materials.new(name)
		m.use_nodes = True
		nodes, links = m.node_tree.nodes, m.node_tree.links
		nodes.clear()
		diffuse, target, out = nodes.new("ShaderNodeBsdfDiffuse"), nodes.new("ShaderNodeTexImage"), nodes.new("ShaderNodeOutputMaterial")
		diffuse.inputs[0].default_value = (albedo, albedo, albedo * 0.94, 1)
		target.image = image
		nodes.active = target
		links.new(diffuse.outputs[0], out.inputs[0])
		for obj in objects: obj.data.materials.append(m)
	getattr(shell, "stage", lambda s: street())(stand_in)
	world = bpy.data.worlds.new("sky")
	scene.world = world
	world.use_nodes = True
	n, l = world.node_tree.nodes, world.node_tree.links
	coord, split, ramp = n.new("ShaderNodeTexCoord"), n.new("ShaderNodeSeparateXYZ"), n.new("ShaderNodeValToRGB")
	l.new(coord.outputs["Generated"], split.inputs[0])
	l.new(split.outputs[2], ramp.inputs[0])
	ramp.color_ramp.elements[0].color = (1.06, 1.0, 0.95, 1)
	ramp.color_ramp.elements[1].color = (0.93, 1.0, 1.12, 1)
	l.new(ramp.outputs[0], n["Background"].inputs[0])
	bpy.ops.object.select_all(action="DESELECT")
	for obj in objects: obj.select_set(True)
	bpy.context.view_layer.objects.active = objects[0]
	began = time.time()
	bpy.ops.object.bake(type="DIFFUSE", pass_filter={"DIRECT", "INDIRECT"}, margin=3, use_clear=True)
	print(f"bake {time.time() - began:.0f} s")
	data = np.empty(w * h * 4, np.float32)
	image.pixels.foreach_get(data)
	return data.reshape(h, w, 4)[::-1, :, :3]


began = time.time()
bpy.ops.wm.read_factory_settings(use_empty=True)
kit = shell.build(tessellate)
pack(kit.charts)
pieces = getattr(shell, "PARTS", [(NAME, (0, 0, 0))])
meshes = make_meshes(kit.charts, len(pieces))
for (name, _), mesh in zip(pieces, meshes):
	write(mesh, name)
if not hasattr(shell, "PARTS"):
	check(meshes[0], S["height"])
	print(len(parts.OPENINGS), "openings")
	with open(os.path.join(OUT, NAME + "_openings.json"), "w") as f:
		json.dump([dict(face=a, u0=round(b, 3), u1=round(c, 3), z0=round(d, 3), z1=round(e, 3)) for a, b, c, d, e in parts.OPENINGS], f, indent="\t")
print(f"mesh {time.time() - began:.0f} s")
if "mesh" not in ARGS:
	sheet, paint = paint_maps(kit.charts)
	save(NAME + "_weather.png", sheet)
	print(f"weather {time.time() - began:.0f} s")
	if "nobake" not in ARGS:
		solid = [m for m in meshes]
		for m in solid: # plants cast no baked shadow
			m.mat = [q for q in m.mat if m.c[q[0][0]][0] < 15.0 / 16 or q[1] != GROUND_MAT]
		light = soften(bake([blender_object(m, np.array(o, float), n) for (n, o), m in zip(pieces, meshes)]).copy(), kit.charts)
		small = paint.reshape(TALL // 2, 2, MAP // 2, 2).mean((1, 3))
		save(NAME + "_light.png", np.concatenate([np.sqrt(np.clip(light, 0, 1)), small[..., None]], 2))
