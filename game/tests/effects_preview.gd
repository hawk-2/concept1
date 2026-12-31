extends Node3D

const ShotEffects = preload("res://combat/shot_effects.gd")
const HitEffects = preload("res://combat/hit_effects.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const Tuning = preload("res://core/tuning.gd")
const CONCRETE := """
shader_type spatial;
render_mode unshaded, shadows_disabled;
varying vec3 world_position;

float hash31(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise31(vec3 p) {
	vec3 a = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float low = mix(mix(hash31(a), hash31(a + vec3(1, 0, 0)), f.x),
		mix(hash31(a + vec3(0, 1, 0)), hash31(a + vec3(1, 1, 0)), f.x), f.y);
	float high = mix(mix(hash31(a + vec3(0, 0, 1)), hash31(a + vec3(1, 0, 1)), f.x),
		mix(hash31(a + vec3(0, 1, 1)), hash31(a + vec3(1, 1, 1)), f.x), f.y);
	return mix(low, high, f.z);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = world_position;
	float broad = noise31(p * 2.1);
	float stains = noise31(p * vec3(10.0, 2.7, 10.0));
	float aggregate = noise31(p * 92.0);
	float fine = noise31(p * 285.0);
	float warp = noise31(p * 83.0);
	float pits = smoothstep(0.68, 0.91, noise31(p * 164.0 + vec3(warp, -warp, warp * 0.5)));
	float footprint = length(fwidth(p * 164.0));
	pits *= mix(1.0, 0.10, smoothstep(0.40, 1.65, footprint));
	float t = broad * 0.14 + stains * 0.08 + aggregate * 0.07 + fine * 0.038 - pits * 0.090;
	float panel = min(abs(fract(p.x * 0.5 + 0.28) - 0.5), abs(fract(p.y / 1.45 + 0.63) - 0.5));
	float wall = 1.0 - smoothstep(0.005, 0.018, abs(p.z));
	float seam = wall * (1.0 - smoothstep(0.001, 0.003, panel)) * 0.15;
	float wash = 0.66 + 0.38 / (1.0 + dot(p - vec3(-0.18, 1.31, 0.1), p - vec3(-0.18, 1.31, 0.1)));
	float contact = 0.82 + smoothstep(0.0, 0.2, p.y + p.z) * 0.18;
	ALBEDO = (vec3(0.205, 0.192, 0.171) + t - seam) * wash * contact;
}
"""

@onready var _effects: ShotEffects = $ShotEffects
@onready var _camera: Camera3D = $Camera3D

var _failed: bool
var _shot_dir: String
var _hits := HitEffects.new()
var _rifle := RifleView.new()


func _ready() -> void:
	get_window().title = "Bullet Effects Preview"
	get_window().size = Vector2i(960, 540)
	_shot_dir = ProjectSettings.globalize_path("res://../../../shots/night").simplify_path()
	if not DirAccess.dir_exists_absolute(_shot_dir):
		push_error("Could not open screenshot directory %s" % _shot_dir)
		get_tree().quit(1)
		return

	_make_room()
	add_child(_hits)
	_camera.add_child(_rifle)
	_effects._rng.seed = 73
	_hits._rng.seed = 73
	seed(73)
	await _rifle_captures()
	_rifle.hide()
	_effects.clear()
	await _hit_comparison()

	var hit := Vector3(0.0, 1.16, 0.0)
	_camera.position = Vector3(0.21, 1.24, 0.45)
	_camera.fov = 33.0
	_camera.look_at(hit + Vector3(0.012, 0.022, 0.027))
	_effects.impact(hit, Vector3.BACK)
	_effects.surface_blast(hit, Vector3.BACK)
	_freeze(0.053)
	await _capture("combat_impact.png")

	_effects.clear()
	_camera.position = Vector3(-0.45, 1.30, 3.42)
	_camera.fov = 47.0
	_camera.look_at(Vector3(0.07, 1.03, 0.76))
	_effects.bullet(Vector3(-9.5, 0.93, 1.05), Vector3(14.0, 1.50, 0.22))
	_freeze(0.031)
	await _capture("combat_tracer.png")

	_effects.clear()
	_camera.fov = 38.0
	var pose := Transform3D(Basis.from_euler(Vector3(-0.94, -0.85, -0.54)), Vector3(-0.06, 0.10, 0.05))
	_effects.casing(pose, Vector3(0.9, 1.0, -0.5))
	_freeze(0.065)
	var in_flight := _effects._casings.slots[0].pose
	var mouth := in_flight.basis.y
	var side := Vector3.BACK.slide(mouth).normalized()
	_camera.position = in_flight.origin + (side * 0.82 + mouth * 0.57) * 0.105
	_camera.look_at(in_flight.origin)
	await _capture("combat_casing.png")
	get_tree().quit(1 if _failed else 0)


func _rifle_captures() -> void:
	_rifle.position = RifleView.HIP
	_rifle.rotation = RifleView.HIP_TURN
	_camera.position = Vector3(0.0, 1.60, 3.40)
	_camera.fov = 76.0
	_camera.look_at(Vector3(0.0, 1.56, 0.0))
	_rifle.kick()
	_rifle._update_firing(0.012, 0.0)
	await _capture("combat_after_rifle.png")

	var size := Vector2i(320, 240)
	var variants := Image.create_empty(size.x * ShotEffects.FLASH_SHAPES, size.y, false, Image.FORMAT_RGBA8)
	for shape in ShotEffects.FLASH_SHAPES:
		_rifle.reset()
		_rifle.position = RifleView.HIP
		_rifle.rotation = RifleView.HIP_TURN
		_rifle.kick()
		_rifle._flash_look.set_shader_parameter(&"shape", float(shape) / float(ShotEffects.FLASH_SHAPES - 1))
		_rifle._flash.rotation.z = -0.17 + shape * 0.67
		_rifle._update_firing(0.006, 0.0)
		var frame: Image = await _render_image()
		frame.convert(Image.FORMAT_RGBA8)
		var scale := Vector2(frame.get_size()) / get_viewport().get_visible_rect().size
		var muzzle := Vector2i(_camera.unproject_position(_rifle.muzzle_position()) * scale)
		variants.blit_rect(frame, Rect2i(muzzle - Vector2i(146, 87), size), Vector2i(size.x * shape, 0))
	_save(variants, "combat_muzzle_variants.png")

	_rifle.reset()
	_rifle.position = RifleView.HIP
	_rifle.rotation = RifleView.HIP_TURN
	for _shot in Tuning.MAGAZINE_SIZE:
		_rifle.kick()
		_effects.fire_muzzle(_rifle.muzzle_transform(), _rifle.muzzle_heat(), false)
		_freeze(Tuning.FIRE_INTERVAL)
		_rifle._update_firing(Tuning.FIRE_INTERVAL, 0.0)
	await _capture("combat_burst_smoke.png")

	_effects.clear()
	_rifle.reparent(self)
	_rifle.transform = Transform3D(Basis.IDENTITY, Vector3(0.28, 1.35, 1.13))
	_rifle._rifle_look.set_shader_parameter(&"near_clip", 1.0)
	_rifle._arm_look.set_shader_parameter(&"near_clip", 1.0)
	_camera.position = Vector3(1.20, 1.54, 0.34)
	_camera.fov = 47.0
	_camera.look_at(_rifle.global_position + Vector3(0.0, 0.01, -0.45))
	_effects.fire_muzzle(_rifle.muzzle_transform(), _rifle.muzzle_heat())
	_freeze(0.012)
	await _capture("combat_opponent_flash.png")
	_effects.clear()
	_camera.position = Vector3(0.76, 1.45, 0.43)
	_camera.look_at(_rifle.global_position + Vector3(0.0, 0.01, -0.58))
	var hot: Image = await _render_image()
	_rifle._update_firing(4.0, 0.0)
	var cold: Image = await _render_image()
	for frame: Image in [hot, cold]:
		frame.convert(Image.FORMAT_RGBA8)
	var comparison := Image.create_empty(960, 380, false, Image.FORMAT_RGBA8)
	var section := Rect2i(240, 84, 480, 380)
	comparison.blit_rect(cold, section, Vector2i.ZERO)
	comparison.blit_rect(hot, section, Vector2i(480, 0))
	_save(comparison, "combat_barrel_heat.png")


func _hit_comparison() -> void:
	_pose_targets()
	_hits.hit(Vector3(-0.64, 1.44, 0.73), Vector3.FORWARD, false, false)
	_hits.hit(Vector3(0.0, 1.64, 0.62), Vector3.FORWARD, true, false)
	_hits.hit(Vector3(0.64, 1.64, 0.62), Vector3.FORWARD, true, true)
	_hits.set_process(false)
	_hits._process(0.031)
	await _capture("combat_hit_comparison.png")
	_hits.clear()
	for target: Node in $Targets.get_children():
		target.queue_free()


func _pose_targets() -> void:
	_camera.position = Vector3(0.0, 1.55, 2.70)
	_camera.fov = 33.0
	_camera.look_at(Vector3(0.0, 1.36, 0.6))
	var shell := StandardMaterial3D.new()
	shell.albedo_color = Color(0.16, 0.18, 0.20)
	shell.metallic = 0.45
	var visor := StandardMaterial3D.new()
	visor.albedo_color = Color(0.065, 0.20, 0.25)
	visor.emission_enabled = true
	visor.emission = Color(0.035, 0.12, 0.16)
	for x: float in [-0.64, 0.0, 0.64]:
		_slab(Vector3(x, 1.24, 0.60), Vector3(0.32, 0.45, 0.20), shell, $Targets)
		_slab(Vector3(x, 1.47, 0.58), Vector3(0.10, 0.13, 0.10), shell, $Targets)
		for side: float in [-1.0, 1.0]:
			_slab(Vector3(x + side * 0.20, 1.36, 0.59), Vector3(0.12, 0.18, 0.18), shell, $Targets)
		var head := SphereMesh.new()
		head.radius = 0.108
		head.height = 0.222
		var helmet := MeshInstance3D.new()
		helmet.mesh = head
		helmet.material_override = shell
		helmet.position = Vector3(x, 1.62, 0.60)
		$Targets.add_child(helmet)
		_slab(Vector3(x, 1.64, 0.695), Vector3(0.16, 0.045, 0.038), visor, $Targets)


func _freeze(age: float) -> void:
	_effects.set_process(false)
	_effects._process(age)


func _capture(filename: String) -> void:
	_save(await _render_image(), filename)


func _render_image() -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _save(frame: Image, filename: String) -> void:
	var path := _shot_dir.path_join(filename)
	var error := frame.save_png(path)
	if error == OK:
		print("Saved ", path)
	else:
		push_error("Could not save %s (error %d)" % [path, error])
		_failed = true


func _make_room() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-32, 36, 0)
	light.light_energy = 0.85
	add_child(light)
	var shader := Shader.new()
	shader.code = CONCRETE
	var material := ShaderMaterial.new()
	material.shader = shader
	_slab(Vector3(0.0, 1.5, -0.08), Vector3(12.0, 3.0, 0.16), material)
	_slab(Vector3(0.0, -0.08, 4.0), Vector3(12.0, 0.16, 8.0), material)
	_slab(Vector3(-3.3, 1.5, 1.0), Vector3(0.29, 3.0, 2.0), material)
	_slab(Vector3(2.4, 0.23, 0.21), Vector3(1.6, 0.46, 0.42), material)


func _slab(center: Vector3, size: Vector3, material: Material, container: Node = null) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var slab := MeshInstance3D.new()
	slab.mesh = mesh
	slab.position = center
	slab.material_override = material
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(container if container != null else self).add_child(slab)

