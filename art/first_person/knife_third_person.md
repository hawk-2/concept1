# Third-person knife poses (reverse grip)

For `game/player/body/cyborg.gd`. A key is the knife mesh's place from the right shoulder along the aim, then its turn
(`Basis.from_euler`), the same form as `CUTS`. Converted from `knife_motion.gd` with the shoulder at 0.2,-0.25,0 from the eye;
tune by eye.

- Hand: use `WeaponGrips.KNIFE_REVERSE_RIGHT` instead of `KNIFE_RIGHT`, curls as `weapon_view.gd` `KNIFE_CURL`.
- Guard (replaces `KNIFE_HOLD`; it now needs a turn too): Vector3(0.00, 0.10, -0.41), Vector3(-0.50, -1.38, -2.49). The blade
  points out to the knife-hand side and down, not forward; the free hand is a closed fist.

## Slash (right to left)

- 0.065 s, wound up: Vector3(0.09, 0.23, -0.41), Vector3(-1.20, -0.98, -1.26)
- 0.120 s, on target: Vector3(-0.34, 0.45, -0.50), Vector3(-0.83, -0.88, -1.24)
- 0.170 s, end: Vector3(-0.41, 0.19, -0.46), Vector3(-0.62, -1.26, -1.27)
- 0.220 s, overshoot: Vector3(-0.45, 0.15, -0.44), Vector3(-0.58, -1.35, -1.24)
- held to 0.265 s
- back on guard at 0.53 s

## Backhand (left to right)

- 0.065 s, wound up: Vector3(-0.47, 0.16, -0.43), Vector3(-1.20, 0.98, 1.19)
- 0.120 s, on target: Vector3(-0.06, 0.45, -0.50), Vector3(-0.83, 0.88, 1.24)
- 0.170 s, end: Vector3(0.06, 0.22, -0.45), Vector3(-0.67, 1.25, 1.32)
- 0.220 s, overshoot: Vector3(0.08, 0.17, -0.44), Vector3(-0.72, 1.30, 1.31)
- held to 0.265 s
- back on guard at 0.53 s

## Heavy stab

- 0.232 s, wound up: Vector3(0.05, 0.39, -0.38), Vector3(-0.52, 0.26, 3.11)
- 0.300 s, on target: Vector3(-0.09, 0.44, -0.62), Vector3(-0.77, 0.63, 2.90)
- 0.345 s, end: Vector3(-0.11, 0.32, -0.61), Vector3(-0.83, 0.56, 2.92)
- 0.440 s, overshoot: Vector3(-0.12, 0.30, -0.61), Vector3(-0.86, 0.57, 2.91)
- held to 0.6 s, then out by 0.79 s: Vector3(0.00, 0.25, -0.41), Vector3(-0.67, 0.31, -3.06)
- back on guard at 1.08 s

The light slash is reported at its hit, so a remote body starts on the "on target" key, as now; the chain alternates the two.
The heavy stab is told apart by `Weapon.KNIFE_HEAVY` on the shot message and does not take a turn in the chain.

## The blade itself

`knife_body.res` (464 triangles) is the same design as the held one, so putting it in the body's hand is enough; the
grip, pommel end and tip are where the old knife had them. To match it elsewhere: two black plated rails (spine above,
edge below) round a lit red core, in three segments stepped down toward an angular tip; a tall emitter block with a red
window each side; an eight-sided ribbed grip; a knuckle bow with three studs and a red line that closes round the fist;
a steel wedge pommel. Built by `weapons.py` `knife()`; `show.py -- knife <png>` pictures it.
