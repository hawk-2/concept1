extends RefCounted
## Ruin district geometry. Bounds are in metres and each part is local to its lot.
## Part records hold a name, an AABB and a facade finish.

const CELL := 12.0
const FOOTPRINT := 8.0
const BOUND := 30.0
const CEILING := 30.0
## The jetpack's height limit: the tallest building roof (12 m) plus 2.
const JET_CEILING: float = 14.0
const ROW_NAMES: Array[String] = ["A", "B", "C", "D", "E"]
const COLUMNS := 5
const HEIGHTS := [
	[3.0, 6.0, 9.0, 6.0, 3.0],
	[6.0, 9.0, 6.0, 12.0, 6.0],
	[9.0, 3.0, 12.0, 3.0, 9.0],
	[6.0, 12.0, 6.0, 9.0, 6.0],
	[3.0, 6.0, 9.0, 6.0, 3.0],
]

## Opposite corners, on low roofs out of each other's sight: the farthest the plan allows.
const SPAWNS: Array[Vector3] = [Vector3(-24.5, 3, 26.5), Vector3(26.5, 3, -24.5)]
const SPAWN_DIRECTIONS: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK]
const TARGET := Vector3(12, 9, 12)
const TARGET_DIRECTION := Vector3.LEFT

## Shell, quarter turn, brick and coat. Empty names use the custom masonry.
const PLOTS := [
	[["", 0, 0, 0], ["", 0, 0, 0], ["works", 2, 1, 0], ["", 0, 0, 0], ["", 0, 0, 0]],
	[["office", 1, 0, 2], ["modern", 0, 0, 0], ["stores", 3, 1, 0], ["mill", 2, 0, 0], ["frame", 0, 0, 0]],
	[["", 0, 0, 0], ["", 0, 0, 0], ["silo", 0, 0, 0], ["", 0, 0, 0], ["modern", 3, 2, 0]],
	[["stores", 2, 3, 0], ["", 0, 0, 0], ["office", 0, 1, 1], ["works", 3, 2, 0], ["office", 2, 0, 3]],
	[["", 0, 0, 0], ["frame", 2, 1, 0], ["modern", 2, 1, 0], ["stores", 1, 2, 0], ["", 0, 0, 0]],
]

## Finish names select trims and the existing facade scan layers.
enum Finish { BRICK, BLOCK, SHAFT, CAP, SLAB, PIER, TANK, STEEL, DECK, RAIL, SHED, MONITOR }

const OPEN_LOTS := [Vector2i(1, 3), Vector2i(5, 5)]

## Grade-level pedestrian lanes follow the open branches around the yards.
const LANES := [
	[Vector2(-6, -27), Vector2(-6, 27)],
	[Vector2(6, -27), Vector2(6, 27)],
	[Vector2(-18, -18), Vector2(-18, 11.3)],
	[Vector2(18, -27), Vector2(18, -13.25)],
	[Vector2(18, -6), Vector2(18, 27)],
	[Vector2(-27, -6), Vector2(27, -6)],
	[Vector2(-27, 6), Vector2(27, 6)],
	[Vector2(-18, -18), Vector2(5, -18)],
	[Vector2(14.4, -18), Vector2(18, -18)],
	[Vector2(-27, 18), Vector2(-13.55, 18)],
	[Vector2(-5, 18), Vector2(11, 18)],
	[Vector2(18, 18), Vector2(27, 18)],
]

const PRIMARY := {
	Vector2i(1, 1): [AABB(Vector3(-4, 0, -3.65), Vector3(8, 4.2, 7.65)), Finish.BRICK],
	Vector2i(2, 1): [AABB(Vector3(-4, 0, -4), Vector3(8, 6, 8)), Finish.BRICK],
	Vector2i(4, 1): [AABB(Vector3(-4, 0, -3.65), Vector3(7.75, 6, 7.65)), Finish.BRICK],
	Vector2i(2, 3): [AABB(Vector3(-3.8, 0, -3.8), Vector3(7.8, 3, 4.9)), Finish.BRICK],
	Vector2i(4, 3): [AABB(Vector3(-4, 0, -1.1), Vector3(7.8, 3, 4.9)), Finish.BRICK],
	Vector2i(5, 1): [AABB(Vector3(0.6, 0, -1.2), Vector3(3.4, 3, 5.2)), Finish.BRICK],
	Vector2i(2, 4): [AABB(Vector3(0.6, 0, -4), Vector3(3.4, 12, 8)), Finish.BRICK],
	Vector2i(1, 5): [AABB(Vector3(-1.5, 0, -4), Vector3(5.5, 3, 8)), Finish.BRICK],
}

const STRUCTURES := {
	# A continuous freight block turns down the west side of the street.
	Vector2i(1, 1): [
		["FreightTransferHall", AABB(Vector3(4, 0, -3.4), Vector3(4, 5.4, 6.2)), Finish.BRICK],
		["FreightWestWing", AABB(Vector3(-3.75, 0, 4), Vector3(5.9, 4.2, 4)), Finish.BRICK],
	],
	# Freight Exchange: a two-roof conveyor bridge with a clear street below.
	Vector2i(2, 1): [
		["HeadHouse", AABB(Vector3(-2.6, 6, -2.8), Vector3(5.2, 3, 5.5)), Finish.BRICK],
		["ConveyorDeck", AABB(Vector3(-2, 8.32, 2.67), Vector3(4, 0.68, 5.41)), Finish.DECK],
	],
	Vector2i(1, 2): [
		["FreightOffice", AABB(Vector3(-4, 6, -0.4), Vector3(3.4, 2.6, 4.4)), Finish.BRICK],
		["FreightCap", AABB(Vector3(-4, 8.6, -0.4), Vector3(3.4, 0.65, 4.4)), Finish.SHED],
	],

	# Boiler Works: stepped square chimney, a second stack and a low coal yard.
	Vector2i(4, 2): [
		["BoilerCourtSouth", AABB(Vector3(4, 0, 0.8), Vector3(4, 6, 3.2)), Finish.BRICK],
		["BoilerHouse", AABB(Vector3(-4, 12, -4), Vector3(5.1, 3.25, 6.25)), Finish.BRICK],
		["ChimneyPlinth", AABB(Vector3(-2.8, 15.25, -2.65), Vector3(2.65, 0.65, 2.65)), Finish.CAP],
		["ChimneyShaft", AABB(Vector3(-2.55, 15.9, -2.4), Vector3(2.15, 4.5, 2.15)), Finish.SHAFT],
		["ChimneyShoulder", AABB(Vector3(-2.45, 20.4, -2.3), Vector3(1.95, 2.6, 1.95)), Finish.SHAFT],
		["ChimneyCrown", AABB(Vector3(-2.69, 23, -2.54), Vector3(2.43, 0.45, 2.43)), Finish.CAP],
	],
	Vector2i(4, 1): [
		["BoilerCourtWest", AABB(Vector3(-4, 0, 4), Vector3(4, 6, 4)), Finish.BRICK],
		["DraftTower", AABB(Vector3(0.3, 6, -3.65), Vector3(3.45, 3, 3.55)), Finish.BLOCK],
		["DraftStack", AABB(Vector3(1.5, 9, -2.45), Vector3(1.05, 6.2, 1.15)), Finish.SHAFT],
		["DraftCrown", AABB(Vector3(1.31, 15.2, -2.64), Vector3(1.43, 0.38, 1.53)), Finish.CAP],
	],
	Vector2i(5, 1): [
		["CoalYardWall", AABB(Vector3(0.6, 0, -3.5), Vector3(3.4, 2.4, 2.3)), Finish.BLOCK],
		["CoalHoist", AABB(Vector3(0.6, 3, 1.45), Vector3(3.4, 1.2, 2.55)), Finish.SHED],
	],
	Vector2i(5, 2): [
		["BoilerCourtEast", AABB(Vector3(0.6, 0, -8), Vector3(3.4, 3, 4)), Finish.BRICK],
		["FanHousing", AABB(Vector3(0.6, 6, -4), Vector3(3.4, 2.4, 3.85)), Finish.SHED],
	],

	# A broad open railway yard, with low brick coal bins off the travel lanes.
	Vector2i(1, 3): [
		["RailCoalNorth", AABB(Vector3(-3.4, 0, -2.6), Vector3(1.75, 0.62, 4.1)), Finish.BLOCK],
		["RailCoalSouth", AABB(Vector3(-3.4, 0, 1.5), Vector3(3.4, 0.62, 1.3)), Finish.BLOCK],
	],

	# Broken Mill: the roof and two floors broke away from the street-side bays.
	Vector2i(2, 4): [
		["MillLoadingWing", AABB(Vector3(-8, 0, 1.85), Vector3(4, 3.12, 2.15)), Finish.BRICK],
		["MillRearWing", AABB(Vector3(-4, 0, 1.8), Vector3(4.6, 9, 2.2)), Finish.BRICK],
		["MillFirstFloor", AABB(Vector3(-3.9, 3.12, -3.9), Vector3(4.5, 0.38, 5.7)), Finish.SLAB],
		["MillFirstPier", AABB(Vector3(-3.9, 0, -3.9), Vector3(0.54, 3.12, 0.54)), Finish.PIER],
		["MillOuterPier", AABB(Vector3(-3.9, 0, 0.38), Vector3(0.54, 6.4, 0.54)), Finish.PIER],
		["MillSecondFloor", AABB(Vector3(-3.9, 6.4, -2.1), Vector3(4.5, 0.4, 3.9)), Finish.SLAB],
		["MillBrokenBay", AABB(Vector3(-1.04, 6.4, -3.9), Vector3(1.64, 0.4, 1.8)), Finish.SLAB],
		["MillRoofRemnant", AABB(Vector3(-1.78, 9.82, -0.3), Vector3(2.38, 0.4, 2.1)), Finish.SLAB],
	],
	Vector2i(1, 5): [
		["AshLink", AABB(Vector3(4, 0, -1.2), Vector3(4, 3.3, 3.6)), Finish.BRICK],
		["AshStore", AABB(Vector3(-4, 0, -0.15), Vector3(2.5, 2.05, 4.15)), Finish.BLOCK],
		["AshHatch", AABB(Vector3(0.5, 3, 0.55), Vector3(3.5, 1.3, 3.45)), Finish.SHED],
	],
	Vector2i(2, 5): [
		["MillSouthWing", AABB(Vector3(0.6, 0, -8), Vector3(3.4, 6, 4)), Finish.BRICK],
		["SouthMachineRoom", AABB(Vector3(-4, 6, 0.95), Vector3(4.2, 2.7, 3.05)), Finish.SHED],
	],
	Vector2i(2, 3): [
		["PumpReturn", AABB(Vector3(0.95, 0, 1.1), Vector3(3.05, 2.35, 2.65)), Finish.BLOCK],
	],
	Vector2i(4, 3): [
		["GarageReturn", AABB(Vector3(-4, 0, -3.75), Vector3(3.05, 2.35, 2.65)), Finish.BLOCK],
	],

	# Waterworks: plated tank with legible air between the legs.
	Vector2i(5, 4): [
		["TankLegNW", AABB(Vector3(-2.38, 6, -2.57), Vector3(0.54, 4.55, 0.54)), Finish.STEEL],
		["TankLegNE", AABB(Vector3(2.04, 6, -2.57), Vector3(0.54, 4.55, 0.54)), Finish.STEEL],
		["TankLegSW", AABB(Vector3(-2.38, 6, 1.83), Vector3(0.54, 4.55, 0.54)), Finish.STEEL],
		["TankLegSE", AABB(Vector3(2.04, 6, 1.83), Vector3(0.54, 4.55, 0.54)), Finish.STEEL],
		["TankUnderframe", AABB(Vector3(-2.38, 10.55, -2.57), Vector3(4.96, 0.56, 4.94)), Finish.DECK],
		["HeaderTank", AABB(Vector3(-2.38, 11.11, -2.57), Vector3(4.96, 3.2, 4.94)), Finish.TANK],
		["TankCoping", AABB(Vector3(-2.38, 14.31, -2.57), Vector3(4.96, 0.28, 4.94)), Finish.STEEL],
		["TankInspectionHatch", AABB(Vector3(-0.1, 14.59, -0.25), Vector3(1.4, 0.41, 1.4)), Finish.STEEL],
	],
	Vector2i(5, 3): [
		["ValveRoom", AABB(Vector3(0.75, 9, -4), Vector3(3.25, 2.4, 3.9)), Finish.BRICK],
	],
	Vector2i(4, 5): [
		["FilterWing", AABB(Vector3(1.25, 0, -8), Vector3(2.75, 5.3, 4)), Finish.BRICK],
		["FilterHouse", AABB(Vector3(0.55, 6, -4), Vector3(3.45, 2.95, 4.4)), Finish.SHED],
	],

	# Silo switchgear marks the middle, with equal approach clearances from both spawns.
	Vector2i(3, 3): [
		["Switchgear", AABB(Vector3(-1.25, 12, -1.8), Vector3(2.5, 2.2, 3.6)), Finish.SHED],
	],
}

## Three sawtooth roof lights over each workshop, with their high panes facing east.
const MONITORS := {
	Vector2i(3, 1): Vector3(-2.8, 9, -2.8),
	Vector2i(3, 5): Vector3(-2.8, 9, -1.4),
}

## Low cover on intact roofs. Plot, offset, size and facade piece.
## Tops nobody is meant to mantle onto, by the start of the part name.
const UNREACHABLE: Array[String] = ["ChimneyShaft", "ChimneyShoulder", "ChimneyCrown", "ChimneyPlinth", "DraftStack", "DraftCrown", "Monitor", "Parapet"]

const ROOF_PROPS := [
	[Vector2i(3, 3), Vector2(-2.05, -1.5), Vector3(1.5, 1.15, 2.5), "motor"],
	[Vector2i(5, 3), Vector2(-1.4, -1.4), Vector3(2.8, 1.2, 2.8), "rooflight"],
	[Vector2i(4, 2), Vector2(2.3, 0.2), Vector3(1, 1.2, 3), "chimney"],
	[Vector2i(3, 1), Vector2(0, 2.3), Vector3(5.6, 1.1, 0.8), "duct"],
	[Vector2i(3, 5), Vector2(0, -2.3), Vector3(5.6, 1.1, 0.8), "duct"],
	[Vector2i(1, 2), Vector2(1.2, -1), Vector3(2, 2, 2), "cistern"],
]

## Jetpack landing spots, in world metres: name, deck, finish, then its parapets and supports.
## A deck is flat and at least 1.8 m each way. A parapet covers one side only.
const PERCHES := [
	# Rail yard: a coal gantry and, above it, the arm of a crane with its counterweight.
	["YardGantry", AABB(Vector3(-27.9, 4.85, -1.2), Vector3(4.6, 0.35, 2.4)), Finish.DECK, [
		["Brace", AABB(Vector3(-27.9, 0, -0.18), Vector3(0.35, 4.85, 0.35)), Finish.STEEL],
		["Brace", AABB(Vector3(-23.65, 0, -0.18), Vector3(0.35, 4.85, 0.35)), Finish.STEEL],
		["Parapet", AABB(Vector3(-27.9, 5.2, -1.2), Vector3(2.6, 1.1, 0.18)), Finish.SHED],
	]],
	["CraneArm", AABB(Vector3(-26, 8.8, -4), Vector3(5.8, 0.4, 1.9)), Finish.RAIL, [
		["Brace", AABB(Vector3(-20.9, 0, -3.4), Vector3(0.7, 8.8, 0.7)), Finish.STEEL],
		["Parapet", AABB(Vector3(-20.45, 9.2, -4), Vector3(0.25, 1.1, 1.9)), Finish.TANK],
	]],
	# Turning yard: what is left of two floors.
	["YardSlabLow", AABB(Vector3(20.2, 3, 24.2), Vector3(3.6, 0.4, 3.6)), Finish.SLAB, [
		["Brace", AABB(Vector3(20.2, 0, 24.2), Vector3(0.54, 3, 0.54)), Finish.PIER],
		["Brace", AABB(Vector3(20.2, 0, 27.26), Vector3(0.54, 3, 0.54)), Finish.PIER],
		["Parapet", AABB(Vector3(20.2, 3.4, 27.6), Vector3(2, 1, 0.2)), Finish.BLOCK],
	]],
	["YardSlabHigh", AABB(Vector3(23.8, 6.6, 20.2), Vector3(4, 0.4, 3.2)), Finish.SLAB, [
		["Brace", AABB(Vector3(27.26, 0, 20.2), Vector3(0.54, 6.6, 0.54)), Finish.PIER],
		["Brace", AABB(Vector3(27.26, 0, 22.86), Vector3(0.54, 6.6, 0.54)), Finish.PIER],
		["Brace", AABB(Vector3(23.8, 0, 20.2), Vector3(0.54, 6.6, 0.54)), Finish.PIER],
		["Brace", AABB(Vector3(22.4, 6.6, 20.2), Vector3(1.4, 0.4, 1.8)), Finish.SLAB],
		["Parapet", AABB(Vector3(27.6, 7, 20.2), Vector3(0.2, 1.1, 2.2)), Finish.BRICK],
	]],
	# Coal chute head beside the hoist.
	["ChuteDeck", AABB(Vector3(20.2, 5.85, -28), Vector3(4.2, 0.35, 2.4)), Finish.DECK, [
		["Brace", AABB(Vector3(22, 0, -28), Vector3(0.7, 5.85, 0.35)), Finish.STEEL],
		["Parapet", AABB(Vector3(20.2, 6.2, -28), Vector3(2.6, 1.1, 0.18)), Finish.SHED],
	]],
	# Landings on faces that look onto a yard or the boundary, never across a street.
	["FilterBalcony", AABB(Vector3(16, 3.7, 23.8), Vector3(1.9, 0.3, 2.8)), Finish.SLAB, [
		["Brace", AABB(Vector3(16, 3.15, 24), Vector3(1, 0.55, 0.3)), Finish.STEEL],
		["Brace", AABB(Vector3(16, 3.15, 26.1), Vector3(1, 0.55, 0.3)), Finish.STEEL],
		["Parapet", AABB(Vector3(17.72, 4, 23.8), Vector3(0.18, 1.1, 1.2)), Finish.SHED],
	]],
	["TankLanding", AABB(Vector3(22, 3.35, 16), Vector3(3, 0.25, 1.9)), Finish.DECK, [
		["Brace", AABB(Vector3(22.2, 2.8, 16), Vector3(0.22, 0.55, 1)), Finish.STEEL],
		["Brace", AABB(Vector3(24.6, 2.8, 16), Vector3(0.22, 0.55, 1)), Finish.STEEL],
		["Parapet", AABB(Vector3(22, 3.6, 16), Vector3(0.15, 1, 1.9)), Finish.STEEL],
	]],
	["ValveBalcony", AABB(Vector3(18.1, 5.5, -1.6), Vector3(1.9, 0.3, 3)), Finish.SLAB, [
		["Brace", AABB(Vector3(19, 4.95, -1.4), Vector3(1, 0.55, 0.3)), Finish.STEEL],
		["Brace", AABB(Vector3(19, 4.95, 0.9), Vector3(1, 0.55, 0.3)), Finish.STEEL],
		["Parapet", AABB(Vector3(18.1, 5.8, 0.3), Vector3(0.18, 1.1, 1.1)), Finish.SHED],
	]],
	# Silo catwalk over the low pump house.
	["SiloCatwalk", AABB(Vector3(-5.9, 8.15, -1.6), Vector3(1.9, 0.25, 3.2)), Finish.DECK, [
		["Brace", AABB(Vector3(-5, 7.35, -1.4), Vector3(1, 0.8, 0.22)), Finish.STEEL],
		["Brace", AABB(Vector3(-5, 7.35, 1.18), Vector3(1, 0.8, 0.22)), Finish.STEEL],
		["Parapet", AABB(Vector3(-5.9, 8.4, -1.6), Vector3(0.15, 1.1, 3.2)), Finish.STEEL],
	]],
	# Frame of a fallen sign, with half its board still up.
	["SignFrame", AABB(Vector3(-24, 4, -8), Vector3(3, 0.2, 1.9)), Finish.RAIL, [
		["Brace", AABB(Vector3(-23.9, 3.45, -8), Vector3(0.2, 0.55, 1)), Finish.STEEL],
		["Brace", AABB(Vector3(-21.3, 3.45, -8), Vector3(0.2, 0.55, 1)), Finish.STEEL],
		["Parapet", AABB(Vector3(-24, 4.2, -6.22), Vector3(1.5, 1.2, 0.12)), Finish.SHED],
	]],
]


## Every box of every perch: name, world bounds, finish.
static func perch_parts() -> Array:
	var result := []
	for perch: Array in PERCHES:
		result.append(["Perch" + perch[0], perch[1], perch[2]])
		for i: int in (perch[3] as Array).size():
			var extra: Array = perch[3][i]
			result.append(["%s%s%d" % [extra[0], perch[0], i], extra[1], extra[2]])
	return result


static func cell_center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x - 3, 0, cell.y - 3) * CELL


static func height_at(cell: Vector2i) -> float:
	return primary_bounds(cell).end.y


static func primary_bounds(cell: Vector2i) -> AABB:
	if cell in OPEN_LOTS:
		return AABB()
	if PRIMARY.has(cell):
		return PRIMARY[cell][0]
	var half := FOOTPRINT * 0.5
	return AABB(Vector3(-half, 0, -half), Vector3(FOOTPRINT, HEIGHTS[cell.y - 1][cell.x - 1], FOOTPRINT))


static func parts_at(cell: Vector2i) -> Array:
	var parts: Array = STRUCTURES.get(cell, [])
	if not MONITORS.has(cell):
		return parts
	var at: Vector3 = MONITORS[cell]
	var monitors := parts.duplicate()
	monitors.append(["MonitorCurb%d" % cell.y, AABB(at, Vector3(5.6, 0.52, 4.2)), Finish.SHED])
	const WIDTH := 5.6 / 3.0
	const DEPTH := 4.2
	const PITCH := 0.30
	const RISERS := 4
	for bay in 3:
		var corner := at + Vector3(bay * WIDTH, 0.52, 0)
		var step := WIDTH / RISERS
		# Fill underneath each pitched slab. The steps sit below its weather face.
		for i in RISERS:
			var high := 0.03 + step * (i + 0.5) * tan(PITCH)
			var fill := AABB(corner + Vector3(i * step, 0, 0), Vector3(step, high, DEPTH))
			var finish := Finish.MONITOR if i == RISERS - 1 else Finish.SHED
			monitors.append(["Monitor%d_%dRiser%d" % [cell.y, bay, i], fill, finish])
		var center := corner + Vector3(WIDTH * 0.5, 0.075 + WIDTH * 0.5 * tan(PITCH), DEPTH * 0.5)
		var size := Vector3(WIDTH / cos(PITCH), 0.17, DEPTH + 0.09)
		monitors.append(["Monitor%d_%dPitch" % [cell.y, bay], AABB(center - size * 0.5, size), Finish.CAP, PITCH])
	return monitors


static func roof_prop_bounds(prop: Array) -> AABB:
	var offset: Vector2 = prop[1]
	var size: Vector3 = prop[2]
	var base := cell_center(prop[0]) + Vector3(offset.x, height_at(prop[0]), offset.y)
	return AABB(base - Vector3(size.x, 0, size.z) * 0.5, size)
