extends RefCounted
## The weapons put themselves together as they are drawn. Each vertex names its piece in COLOR.a
## (art/first_person/export.py) and view.gdshader moves it by that piece's rows. `u` runs from folded (0) to
## the finished weapon (1); at 1 the shader is told to stop, so an assembled weapon costs what it always did.

const Tuning = preload("res://core/tuning.gd")
const Weapon = Tuning.Weapon

const PIECES := 10
# The part of the draw, as shares of its time, over which u goes 0 to 1. The old weapon is away at FROM.
const FROM := 0.40
const TO := 0.94
# The rifle has its own draw and uses all of its time: from the moment the old weapon is away to the end.
const RIFLE_SPAN := Vector2(0.34, 0.97)
const SETTLE := 0.10 # u after a piece arrives in which it rebounds and comes to rest
const REBOUND := 0.07 # of its travel

# By piece: moved by, turned by (radians, about the pivot), pivot, scaled by, the piece it rides on, u it starts, u it locks.
# With an eighth number the piece starts at home instead: pulled out from `start` to that u, let go, home at `lock`.
# Weapon space: -Z toward the muzzle. Art piece numbers: see rifle.py and weapons.py.
const TABLE := {
	Weapon.RIFLE: {
		1: [Vector3(0, 0, -0.14), Vector3.ZERO, Vector3(0, 0, 0.16), Vector3(0.75, 0.75, 0.8), 0, 0.08, 0.22], # stock
		2: [Vector3(0, 0, 0.17), Vector3.ZERO, Vector3(0, 0.012, -0.44), Vector3(0.7, 0.7, 0.55), 3, 0.24, 0.36], # barrel
		3: [Vector3(0, 0, 0.13), Vector3.ZERO, Vector3(0, 0, -0.16), Vector3(0.86, 0.86, 0.6), 0, 0.22, 0.36], # shroud
		4: [Vector3.ZERO, Vector3(-2.2, 0, 0), Vector3(0, 0.042, -0.10), Vector3.ONE, 0, 0.38, 0.46], # sight flips up
		5: [Vector3(0, -0.20, 0.03), Vector3(0.35, 0, 0), Vector3(0, -0.02, -0.05), Vector3.ONE, 0, 0.36, 0.54], # magazine
		6: [Vector3(0, 0, 0.065), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, 0, 0.60, 0.78, 0.68], # bolt and handle, racked
	},
	Weapon.SNIPER: {
		1: [Vector3(0, 0, -0.17), Vector3.ZERO, Vector3(0, 0, 0.17), Vector3(0.7, 0.7, 0.8), 0, 0.05, 0.36], # stock
		2: [Vector3(0, 0, 0.17), Vector3.ZERO, Vector3(0, 0, -0.18), Vector3(0.82, 0.82, 0.55), 0, 0.12, 0.44], # fore-end
		3: [Vector3(0, 0, 0.34), Vector3.ZERO, Vector3(0, 0.013, -0.505), Vector3(0.8, 0.8, 0.45), 2, 0.34, 0.66], # barrel telescopes
		4: [Vector3(0, -0.012, 0.05), Vector3(0, 0, 1.75), Vector3(0, 0.060, -0.03), Vector3(1, 1, 0.6), 0, 0.44, 0.76], # scope swings up
		5: [Vector3(0, -0.22, 0), Vector3(0.3, 0, 0), Vector3(0, -0.05, -0.07), Vector3.ONE, 0, 0.24, 0.56], # magazine
		6: [Vector3(0, 0, 0.09), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, 0, 0.78, 0.89], # bolt
		7: [Vector3.ZERO, Vector3(-1.35, 0, 0.6), Vector3(-0.052, -0.030, -0.47), Vector3.ONE, 2, 0.66, 0.86], # bipod plates
		8: [Vector3.ZERO, Vector3(-1.35, 0, -0.6), Vector3(0.052, -0.030, -0.47), Vector3.ONE, 2, 0.66, 0.86],
	},
	Weapon.PISTOL: {
		1: [Vector3(0, 0.022, 0.085), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, 0, 0.20, 0.52], # slide
		2: [Vector3(0, 0, 0.075), Vector3.ZERO, Vector3(0, 0.030, -0.08), Vector3(0.8, 0.8, 0.5), 0, 0.46, 0.68], # barrel
		3: [Vector3(-0.075, 0, 0.02), Vector3(0, 0, 0.9), Vector3(-0.024, 0.032, 0), Vector3.ONE, 1, 0.44, 0.74], # slide sides
		4: [Vector3(0.075, 0, 0.02), Vector3(0, 0, -0.9), Vector3(0.024, 0.032, 0), Vector3.ONE, 1, 0.44, 0.74],
		5: [Vector3(0, -0.17, 0.04), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, 0, 0.02, 0.38], # magazine
		6: [Vector3(0, -0.018, 0), Vector3.ZERO, Vector3(0, 0.040, 0), Vector3(1, 0.1, 1), 1, 0.74, 0.88], # sights
	},
	Weapon.KNIFE: {
		1: [Vector3(0, 0, 0.074), Vector3.ZERO, Vector3(0, 0, -0.022), Vector3(0.7, 0.7, 0.2), 0, 0.08, 0.36], # blade root
		2: [Vector3(0, 0, 0.082), Vector3.ZERO, Vector3(0, 0, -0.104), Vector3(0.82, 0.82, 0.5), 1, 0.28, 0.56],
		3: [Vector3(0, 0, 0.082), Vector3.ZERO, Vector3(0, 0, -0.190), Vector3(0.82, 0.82, 0.5), 2, 0.48, 0.74], # tip
		4: [Vector3.ZERO, Vector3(2.85, 0, 0), Vector3(-0.012, -0.048, -0.010), Vector3.ONE, 0, 0.60, 0.87], # guard closes
		5: [Vector3(0, 0, 0.022), Vector3(0, 0, 1.6), Vector3(0, 0, 0.11), Vector3.ONE, 0, 0.72, 0.88], # pommel
	},
}

# Sound moments for the audio library: name, then u. Seconds after the draw starts: see `seconds`.
const SOUNDS := {
	Weapon.RIFLE: [["rifle_unfold", 0.03], ["rifle_stock_lock", 0.22], ["rifle_barrel_lock", 0.36], ["rifle_magazine_seat", 0.54], ["rifle_lock", 0.78]],
	Weapon.SNIPER: [["sniper_unfold", 0.05], ["sniper_magazine_seat", 0.56], ["sniper_barrel_lock", 0.66], ["sniper_scope_lock", 0.76], ["sniper_bipod_lock", 0.86], ["sniper_lock", 0.89]],
	Weapon.PISTOL: [["pistol_unfold", 0.02], ["pistol_slide_snap", 0.52], ["pistol_lock", 0.88]],
	Weapon.KNIFE: [["knife_unfold", 0.08], ["knife_segment", 0.36], ["knife_segment", 0.56], ["knife_segment", 0.74], ["knife_lock", 0.87]],
}


static func seconds(kind: int, u: float) -> float:
	var over := span(kind)
	return lerpf(over.x, over.y, u) * float(Tuning.WEAPONS[kind].draw)


static func span(kind: int) -> Vector2:
	return RIFLE_SPAN if kind == Weapon.RIFLE else Vector2(FROM, TO)


## 0 while the weapon is folded, 1 once it is whole.
static func along(kind: int, progress: float) -> float:
	var over := span(kind)
	return clampf((progress - over.x) / (over.y - over.x), 0.0, 1.0)


## The dip of the whole weapon as the last piece locks. Over by u = 1.
static func jolt(u: float) -> float:
	return sin(clampf((u - 0.86) / 0.14, 0.0, 1.0) * PI) if u < 1.0 else 0.0


## Where one piece is at u, in weapon space. Identity from its lock and settle on.
static func piece(kind: int, index: int, u: float) -> Transform3D:
	if u >= 1.0 or not TABLE[kind].has(index):
		return Transform3D.IDENTITY
	var key: Array = TABLE[kind][index]
	var start: float = key[5]
	var lock: float = key[6]
	var away := 0.0 # 1 folded, 0 home
	if key.size() > 7 and u < lock - SETTLE * 0.6:
		# Drawn out by the hand to a stop, and held there.
		var held: float = key[7]
		var k := clampf((u - start) / (held - start), 0.0, 1.0)
		away = 1.0 - (1.0 - k) * (1.0 - k)
	elif u < lock:
		# Gathers speed into the stop.
		if key.size() > 7:
			start = lock - SETTLE * 0.6
		var k := clampf((u - start) / (lock - start), 0.0, 1.0)
		away = 1.0 - k * k
	else:
		away = REBOUND * sin(clampf((u - lock) / SETTLE, 0.0, 1.0) * PI)
	var turn := Basis.from_euler((key[1] as Vector3) * away)
	var scaled := turn * Basis.from_scale(Vector3.ONE.lerp(key[3], clampf(away, 0.0, 1.0)))
	var pivot: Vector3 = key[2]
	var own := Transform3D(scaled, pivot - scaled * pivot + (key[0] as Vector3) * away)
	var carrier: int = key[4]
	return piece(kind, carrier, u) * own if carrier > 0 else own


## Three rows of four for every piece, as view.gdshader reads them.
static func fill(kind: int, u: float, rows: PackedVector4Array) -> void:
	for index in PIECES:
		var t := piece(kind, index, u)
		var b := t.basis
		rows[index * 3] = Vector4(b.x.x, b.y.x, b.z.x, t.origin.x)
		rows[index * 3 + 1] = Vector4(b.x.y, b.y.y, b.z.y, t.origin.y)
		rows[index * 3 + 2] = Vector4(b.x.z, b.y.z, b.z.z, t.origin.z)
