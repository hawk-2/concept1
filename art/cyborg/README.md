# Cyborg bodies

1. `blender -b --factory-startup -P art/cyborg/export.py -- heavy` (or `climber`; add `draft` for a quick bake) writes `models/`.
2. From the repository root: `godot --headless --path game -s ../art/cyborg/make_bodies.gd` merges the parts into `game/player/body/*.res`. Add `-- arms` for the back arms only; run that whenever `climber_arms.glb` changes.
3. Copy `models/c4_<kind>_light.png` to `game/player/body/<kind>_light.png` and import.

## Two sets

`PLATED` in `game/player/body/model_set.gd` picks the set the game draws: the deeper, layered one (`true`) or the first.
`plated.py` deepens what `body.py` makes and lays flat facets on top. To rebuild the plated set, add `plated` to the
commands above (`export.py -- heavy plated`, `make_bodies.gd -- plated`, and
`blender -b --factory-startup -P art/climber_arms/build_arms.py -- plated`), writing to `models/plated/`,
`game/player/body/plated/` and `climber_arms_plated.glb`. The rifle, flames and first-person hands are shared.
`body_compare.tscn` prints both sets' sizes and saves pictures into `shots/night/`.

| File | Content |
| --- | --- |
| `kit.py` | plates, lofts, hulls, chamfers, sunk windows (`bar`, `slot`), engraved lines (`groove`) |
| `hand.py` | `forearm()`, `palm()`, `segment()`; joints of `game/combat/hands/rigid_hand.gd`; the closed grips come from `../first_person/grips` |
| `../first_person/hands.py` | the plated body wears these forearms and hands, without the finest chamfers; `HandR` is the fist round the knife, `Grip*` the hands on a gun |
| `body.py` | both bodies; hierarchy and rest pose in `build()` |
| `helmet.py` | both heads: plates hung on shared brow, eye, cheek and jaw lines, lapping over a dark core; the outline is one hull per plate |
| `make_bodies.gd` | one mesh per body with the part number in `UV2.x`; also the rifle, its outline hulls, the flames and the merged back arms |
| `models/c4_<kind>.glb` | body parts, `Grip*` (hands closed on the rifle), `*_shell` for the outline |
| `models/c4_<kind>_light.png` | R occlusion, G glow falling on the plates |
| `models/c4_<kind>_hand.glb` | first-person sources: `R/LPalm`, `R/LForearm`, `R/LIndex1..3`, `Middle`, `Ring`, `Little`, `Thumb` |

In the game: `body_rig.gd` parts and joints, `cyborg.gd` posing, `colors.gd` the two colour sets, `back_arms.gd` the climber's arms on the body, `body_preview.tscn` and `body_match.tscn` pictures and cost.
`own_shadow.gd` is the local player's shadows-only copy of the body; `back_arms.gd` attaches it and hangs its back arms.

Rest pose: feet at the origin, facing -Z, symmetric. Every limb runs along its own -Y with its front at -Z.
Skirts (`TassetL/R`) follow the thigh at 0.92 of its pitch. Rail: half size 0.140 x 0.215 m, corner 0.070 m, booster 0.092 m outside it.
The climber's two back rails (radius 0.19 m about the chest's axis, at the heights in arm_rig.gd) and their carriers
(parts `CarriageL/R`) are built in make_bodies.gd, not in Blender. Where a carrier sits comes from `ring()` in arm_rig.gd; bake again when RING_HEIGHT or RING_SPLIT changes.

Vertex colour: R glow, G finish code (1 armour, 0.8 second plate, 0.6 accent, 0.4 steel, 0.2 mechanics, 0 engraved line), B edge light.

## Material values to reuse

One shader (`game/player/body/body.gdshader`); the values live in `game/player/body/colors.gd` (all `source_color`), per player.

| | Black and red | White and blue |
| --- | --- | --- |
| Armour | 0.055, 0.056, 0.064; metal 0.35, rough 0.42 | 0.50, 0.515, 0.55; metal 0.15, rough 0.42 |
| Second plate | 0.026, 0.0265, 0.031; rough 0.46 | 0.20, 0.215, 0.25; rough 0.44 |
| Accent | 0.24, 0.002, 0.004 | 0, 0.115, 0.30 |
| Edge | 0.50, 0.52, 0.58 | 0.86, 0.88, 0.92; gain 0.8 |
| Engraved line | 0.15, 0.155, 0.17 | 0.012, 0.013, 0.017 |
| Mechanics | 0.016, 0.016, 0.018 | 0.022, 0.024, 0.030 |
| Steel | 0.24, 0.25, 0.27 | 0.26, 0.28, 0.32 |
| Glow | 1, 0.03, 0.015; energy 2.6 | 0.004, 0.11, 1.0; energy 2.4 |
| Clear coat, rim | 0.30, 0.10 | 0.25, 0 |

## A matching rifle

Build it as a few large satin armour shells over dark mechanics, with thin bright chamfers on the shells only.
Sink constant-width glow bars with a bright rim into the shells, and use one accent plate and a few light engraved lines.
Drive all colours from the same player parameters, so rifle, hands and body change together.

## Known shortfalls

Toes slightly claw-like; black loses facets in shade;
the back arms are blockier than the bodies.
