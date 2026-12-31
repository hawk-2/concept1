"""Finds whole bricks in a brick scan, so arches and dentils are made of real single bricks.
blender -b --factory-startup -P art/facade/find_bricks.py -- <height.jpg> <color.jpg> [courses 39] [tile in m 3.0] [bricks.json]"""
import json
import os
import sys

import bpy
import numpy as np


def load(path):
	image = bpy.data.images.load(os.path.abspath(path))
	image.colorspace_settings.name = "Non-Color"
	w, h = image.size
	return np.array(image.pixels[:], np.float32).reshape(h, w, 4)[::-1, :, :3]


args = sys.argv[sys.argv.index("--") + 1:]
height, color = load(args[0])[..., 0], load(args[1]).mean(2)
S = len(height)
N = int(args[2]) if len(args) > 2 else 39
TILE = float(args[3]) if len(args) > 3 else 3.0
course = S / N
found = {"long": [], "short": []}
for row in range(N):
	a, b = int(row * course), int((row + 1) * course)
	# The bed joint is the lowest line near the nominal one.
	mid = height[a + int(course * 0.25):b - int(course * 0.25)]
	line = np.convolve(mid.mean(0), np.ones(5) / 5, "same")
	base = np.convolve(np.pad(line, 150, mode="wrap"), np.ones(301) / 301, "valid")
	low = line < base - 0.045
	joints = [i for i in range(1, S) if low[i] and not low[i - 1]]
	ends = [next((j for j in range(i, S) if not low[j]), S - 1) for i in joints]
	for i in range(len(joints) - 1):
		x0, x1 = ends[i], joints[i + 1]
		size = (x1 - x0) * TILE / S
		tone, flat = float(color[a + 12:b - 12, x0:x1].mean()), float(mid[:, x0 + 4:x1 - 4].std()) if x1 - x0 > 12 else 9
		if flat > 0.12:
			continue
		if 0.185 < size < 0.25: found["long"].append((flat, x0 / S, x1 / S, row, tone))
		if 0.085 < size < 0.125: found["short"].append((flat, x0 / S, x1 / S, row, tone))
out = {k: [[round(q, 4) for q in v[1:3]] + [v[3], round(v[4], 3)] for v in sorted(vs)[:40]] for k, vs in found.items()}
print({k: len(v) for k, v in found.items()})
rows = height.mean(1)
phase = max(range(int(course)), key=lambda s: -sum(rows[int(s + k * course) % S] for k in range(N)))
print("bed joint offset, share of a course:", phase / course)
json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), args[4] if len(args) > 4 else "bricks.json"), "w"))
