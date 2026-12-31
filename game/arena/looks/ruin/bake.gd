extends SceneTree
## Offline bake of the ruin textures.
## godot --headless --path game -s res://arena/looks/ruin/bake.gd -- <assets-dl folder> [layers|noise]

# Layer order is fixed: the shaders refer to these numbers.
const SETS: Array[String] = ["cracked_concrete_wall", "broken_brick_wall", "concrete_layers_02",
	"rusty_metal_02", "rust_coarse_01", "concrete_debris", "asphalt_04", "factory_brick"]
const DIR := "res://arena/looks/ruin/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var what: Array = args.slice(1) if args.size() > 1 else ["layers", "noise"]
	if "layers" in what:
		_layers(args[0])
	if "noise" in what:
		_noise_texture()
	quit()


func _layers(source: String) -> void:
	var color := Image.create_empty(4096, 8192, false, Image.FORMAT_RGB8)
	var normal := Image.create_empty(4096, 8192, false, Image.FORMAT_RGB8)
	var arm := Image.create_empty(2048, 4096, false, Image.FORMAT_RGB8)
	for i in SETS.size():
		var folder := source.path_join("ruin2-" + SETS[i])
		var cell := Vector2i(i % 2, i / 2)
		color.blit_rect(_load(folder, "Diffuse", 2048), Rect2i(0, 0, 2048, 2048), cell * 2048)
		normal.blit_rect(_load(folder, "nor_gl", 2048), Rect2i(0, 0, 2048, 2048), cell * 2048)
		# R ambient occlusion, G roughness, B height stretched to the full range.
		var ao := _load(folder, "arm", 1024).get_data()
		var height := _load(folder, "Displacement", 1024).get_data()
		var low := 255
		var high := 0
		for p in range(0, height.size(), 3):
			low = mini(low, height[p])
			high = maxi(high, height[p])
		var span := maxf(1.0, high - low)
		for p in range(0, ao.size(), 3):
			ao[p + 2] = int((height[p] - low) * 255.0 / span)
		var packed := Image.create_from_data(1024, 1024, false, Image.FORMAT_RGB8, ao)
		arm.blit_rect(packed, Rect2i(0, 0, 1024, 1024), cell * 1024)
		print("layer ", i, " ", SETS[i])
	color.save_jpg(ProjectSettings.globalize_path(DIR + "layers_color.jpg"), 0.88)
	normal.save_jpg(ProjectSettings.globalize_path(DIR + "layers_normal.jpg"), 0.9)
	arm.save_jpg(ProjectSettings.globalize_path(DIR + "layers_arm.jpg"), 0.9)


func _load(folder: String, map: String, size: int) -> Image:
	var image := Image.load_from_file(folder.path_join(map + ".jpg"))
	image.convert(Image.FORMAT_RGB8)
	if image.get_width() != size or image.get_height() != size:
		image.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return image


# Value noise with analytic derivative, optionally periodic.
static func _hash(x: int, y: int, seed_value: int) -> float:
	var n := ((x * 73856093) ^ (y * 19349663) ^ (seed_value * 83492791)) & 0x7fffffff
	n = (((n >> 13) ^ n) * 1274126177) & 0x7fffffff
	return float(((n >> 16) ^ n) & 0xffffff) / 16777215.0


static func _noise(x: float, y: float, period: Vector2i, seed_value: int) -> Vector3:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - ix
	var fy := y - iy
	var x0 := posmod(ix, period.x)
	var x1 := posmod(ix + 1, period.x)
	var y0 := posmod(iy, period.y)
	var y1 := posmod(iy + 1, period.y)
	var a := _hash(x0, y0, seed_value)
	var b := _hash(x1, y0, seed_value)
	var c := _hash(x0, y1, seed_value)
	var d := _hash(x1, y1, seed_value)
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var k := a - b - c + d
	return Vector3(a + (b - a) * ux + (c - a) * uy + k * ux * uy,
		6.0 * fx * (1.0 - fx) * (b - a + k * uy), 6.0 * fy * (1.0 - fy) * (c - a + k * ux))


# Derivative-damped fbm: steep slopes suppress finer octaves, which reads as eroded ground.
static func eroded(x: float, y: float, octaves: int, period: Vector2i, seed_value: int) -> float:
	var sum := 0.0
	var amp := 0.5
	var slope := Vector2.ZERO
	var scale := 1
	var total := 0.0
	for i in octaves:
		var n := _noise(x * scale, y * scale, period * scale, seed_value + i)
		slope += Vector2(n.y, n.z) * 0.7
		sum += amp * n.x / (1.0 + 0.45 * slope.length_squared())
		total += amp
		amp *= 0.55
		scale *= 2
	return sum / total


func _noise_texture() -> void:
	var size := 512
	var data := PackedByteArray()
	data.resize(size * size * 4)
	var field := PackedFloat32Array()
	field.resize(size * size)
	var low := 1.0
	var high := 0.0
	for y in size:
		for x in size:
			var value := eroded(x * 6.0 / size, y * 6.0 / size, 6, Vector2i(6, 6), 5)
			field[y * size + x] = value
			low = minf(low, value)
			high = maxf(high, value)
	for y in size:
		for x in size:
			var u := float(x) / size
			var v := float(y) / size
			var p := (y * size + x) * 4
			# R erosion field, G vertical streaks, B speckle, A broad variation.
			data[p] = int((field[y * size + x] - low) / (high - low) * 255.0)
			var streak := _noise(u * 56.0, v * 3.0, Vector2i(56, 3), 31).x * 0.6 \
				+ _noise(u * 131.0, v * 6.0, Vector2i(131, 6), 32).x * 0.4
			data[p + 1] = int(clampf((streak - 0.5) * 1.7 + 0.5, 0.0, 1.0) * 255.0)
			var speck := _noise(u * 64.0, v * 64.0, Vector2i(64, 64), 41).x * 0.55 \
				+ _noise(u * 150.0, v * 150.0, Vector2i(150, 150), 42).x * 0.45
			data[p + 2] = int(clampf((speck - 0.5) * 1.5 + 0.5, 0.0, 1.0) * 255.0)
			var broad := _noise(u * 5.0, v * 5.0, Vector2i(5, 5), 51).x * 0.65 \
				+ _noise(u * 13.0, v * 13.0, Vector2i(13, 13), 52).x * 0.35
			data[p + 3] = int(clampf((broad - 0.5) * 1.6 + 0.5, 0.0, 1.0) * 255.0)
	Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, data).save_png(
		ProjectSettings.globalize_path(DIR + "noise.png"))
	print("noise done")
