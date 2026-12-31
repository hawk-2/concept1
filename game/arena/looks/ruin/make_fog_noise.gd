extends SceneTree
## Writes fog_noise.png: a tiling 64^3 volume stored as an 8x8 sheet of slices.
## B: soft Perlin, the drifting patches in the mist and shafts.
## Run: godot --headless --path game -s res://arena/looks/ruin/make_fog_noise.gd

const N := 64
const TILES := 8

var _rng := RandomNumberGenerator.new()
var _grids := {}


func _initialize() -> void:
	var image := Image.create_empty(N * TILES, N * TILES, false, Image.FORMAT_RGB8)
	var values := PackedFloat32Array()
	values.resize(N * N * N * 3)
	var low := [1e9, 1e9, 1e9]
	var high := [-1e9, -1e9, -1e9]
	var index := 0
	for z in N:
		for y in N:
			for x in N:
				var p := Vector3(x, y, z) / N
				var perlin := _perlin(p, 4) * 0.62 + _perlin(p, 8) * 0.26 + _perlin(p, 16) * 0.12
				var billow := _worley(p, 4) * 0.62 + _worley(p, 8) * 0.25 + _worley(p, 16) * 0.13
				var v := [(perlin * 0.5 + 0.5) * 0.55 + billow * 0.45,
					_worley(p, 8) * 0.6 + _worley(p, 16) * 0.4,
					_perlin(p, 4) * 0.65 + _perlin(p, 8) * 0.35]
				for c in 3:
					values[index + c] = v[c]
					low[c] = minf(low[c], v[c])
					high[c] = maxf(high[c], v[c])
				index += 3
	index = 0
	for z in N:
		for y in N:
			for x in N:
				var color := Color()
				for c in 3:
					color[c] = (values[index + c] - low[c]) / (high[c] - low[c])
				image.set_pixel(z % TILES * N + x, z / TILES * N + y, color)
				index += 3
	image.save_png("res://arena/looks/ruin/fog_noise.png")
	print("fog_noise.png written")
	quit()



# Random vectors on a wrapping lattice, one set per frequency and use.
func _grid(cells: int, kind: int) -> PackedVector3Array:
	var key := cells * 10 + kind
	if not _grids.has(key):
		_rng.seed = 9001 + key
		var grid := PackedVector3Array()
		for i in cells * cells * cells:
			var v := Vector3(_rng.randf(), _rng.randf(), _rng.randf())
			grid.append(v if kind == 0 else (v * 2.0 - Vector3.ONE).normalized())
		_grids[key] = grid
	return _grids[key]


# Inverted cellular noise: 1 at feature points.
func _worley(p: Vector3, cells: int) -> float:
	var grid := _grid(cells, 0)
	var q := p * cells
	var base := Vector3i(q.floor())
	var best := 1.0
	for dz in range(-1, 2):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var c := base + Vector3i(dx, dy, dz)
				var i := posmod(c.x, cells) + cells * (posmod(c.y, cells) + cells * posmod(c.z, cells))
				best = minf(best, q.distance_squared_to(Vector3(c) + grid[i]))
	return 1.0 - sqrt(best)


func _perlin(p: Vector3, cells: int) -> float:
	var grid := _grid(cells, 1)
	var q := p * cells
	var base := Vector3i(q.floor())
	var f := q - Vector3(base)
	var w := f * f * f * (f * (f * 6.0 - Vector3.ONE * 15.0) + Vector3.ONE * 10.0)
	var sum := 0.0
	for k in 8:
		var o := Vector3i(k & 1, (k >> 1) & 1, (k >> 2) & 1)
		var c := base + o
		var i := posmod(c.x, cells) + cells * (posmod(c.y, cells) + cells * posmod(c.z, cells))
		var weight := (w.x if o.x == 1 else 1.0 - w.x) * (w.y if o.y == 1 else 1.0 - w.y) \
			* (w.z if o.z == 1 else 1.0 - w.z)
		sum += grid[i].dot(f - Vector3(o)) * weight
	return sum * 1.4
