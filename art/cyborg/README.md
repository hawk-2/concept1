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

In the game: `body_rig.gd` parts and joints, `cyborg.gd` posing, `colors.gd` lights and finishes, `back_arms.gd` the climber's arms on the body, `body_preview.tscn` and `body_match.tscn` pictures and cost.
`own_shadow.gd` is the local player's shadows-only copy of the body; `back_arms.gd` attaches it and hangs its back arms.

Rest pose: feet at the origin, facing -Z, symmetric. Every limb runs along its own -Y with its front at -Z.
Skirts (`TassetL/R`) follow the thigh at 0.92 of its pitch. Rail: half size 0.140 x 0.215 m, corner 0.070 m, booster 0.092 m outside it.
The climber's two back rails (radius 0.19 m about the chest's axis, at the heights in arm_rig.gd) and their carriers
(parts `CarriageL/R`) are built in make_bodies.gd, not in Blender. Where a carrier sits comes from `ring()` in arm_rig.gd; bake again when RING_HEIGHT or RING_SPLIT changes.

Vertex colour: R glow, G finish code (1 armour, 0.8 second plate, 0.6 accent, 0.4 steel, 0.2 mechanics, 0 engraved line), B edge light.

## Material values to reuse

`game/player/body/body.gdshader`; the values live in `game/player/body/colors.gd` (all `source_color`). Accent lights go by
player slot (red, blue), plates by the "armour" setting (black, white): `FINISHES` holds the two. The gloss is
`gloss.gdshaderinc`, a painted surround mirrored in the plates, with no texture or extra pass. Joints, lines and
mechanics stay matt. The baked occlusion only shades crevices; spread over a plate it reads as grime.

## A matching rifle

Build it as a few large satin armour shells over dark mechanics, with thin bright chamfers on the shells only.
Sink constant-width glow bars with a bright rim into the shells, and use one accent plate and a few light engraved lines.
Drive all colours from the same player parameters, so rifle, hands and body change together.

## Known shortfalls

Toes slightly claw-like; black loses facets in shade;
the back arms are blockier than the bodies.

## Pictures without a window

`godot --headless --path game res://player/body/pose_dump.tscn -- <folder>` writes posed bodies (`knife.json`, `rim.json`);
`res://player/climber_arms/hang_test.tscn -- <folder>` writes `hang.json`. Then
`blender -b --factory-startup -P art/cyborg/render_pose.py -- <dump.json> <folder> <name>` draws a contact sheet.
It repeats `body.gdshader`'s colours, edge light, glow and lift, but not the engine's bloom or tonemap.
