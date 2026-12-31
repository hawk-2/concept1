# First-person rifle, hands and forearms

The rifle is also the one that opponents hold. Everything is original; shapes and finishes come from `../cyborg/kit.py` and `hand.py`.

1. `bash bl.sh export.py rifle` (or `heavy`, `climber`) builds and bakes into `models/`.
2. `godot --headless --path game -s ../art/first_person/make_view.gd`, then import. It writes `game/combat/hands/*` and `game/combat/rifle/rifle.glb`, `rifle_light.png`.
3. After a change to the rifle or a grip, run the steps of `../cyborg/README.md` too: the bodies' closed hands and their rifle come from here.

| File | Content |
| --- | --- |
| `rifle.py`, `hands.py` | the models |
| `fit_cache.py`, `fit.py`, `grips/*.json` | the solver that closes a hand on the rifle, and its results |
| `write_grips.py` | `grips/*.json` to `game/combat/rifle/grips.gd` |
| `fit_path.py -- AIM, REACH, RACK or SETTLE` | the arcs of the left hand between two grips, for the constants in `rifle_view.gd`; `-- gaps` prints finger gaps |
| `check_cuts.py` | how deep the resting hands cut into the rifle |
| `record_motion.gd`, `check_motion.py` | plays every sequence on the real player at 120 Hz; reports pieces that pass through the rifle, and jumps |
| `field.py` | distance to the filled rifle, used by the checks |

## Sniper, pistol and knife

`weapons.py` holds their models and the low third-person meshes (the rifle's low one too).

1. `bash bl.sh export.py <sniper|pistol|knife> [size] [samples]` for the first-person model, and `export.py <rifle|sniper|pistol|knife> 256 6 low` for the body mesh.
2. `godot --headless --path game -s ../art/first_person/make_weapons.gd`, then import. It writes `game/combat/weapons/`.
3. `godot --path game res://combat/weapons/weapons_preview.tscn` renders the pictures.
   `-- sniper <tag>` after it renders only that work, into `shots/night/`.

The knife is held in reverse grip; its guard, draw, slash, backhand and heavy stab are keys in `game/combat/weapons/knife_motion.gd`.

`godot --headless --path game res://combat/weapons/soft_shots.tscn -- cover | knife | weapons <tag>` measures hip cover and draws pictures into `shots/night/` without a window.

## Drawing a weapon

The weapons assemble as they are drawn. `rifle.py` and `weapons.py` `mark(part, piece, first)` number the pieces,
`export.py` stores the number in vertex colour alpha (1 - piece / 32), and `game/combat/weapons/assembly.gd` says
where each piece starts, when it locks and which sound moments there are. `view.gdshader` moves the pieces only
while `assembling` is on, so a finished weapon draws as before (same meshes, same draw calls).
`soft_shots.tscn -- draw` pictures the four draws.
