# Assets and licenses

Every file that did not start as code in this repository is listed here with its source and license.

| Files | Source | License |
| --- | --- | --- |
| `game/combat/rifle/rifle.glb`, `rifle_light.png`, `grips.gd` | Original model, baked light and solved grips, built by `art/first_person/` in Blender 5.3. No downloaded source files. | Project |
| `game/combat/hands/{heavy,climber}_{left,right}.res`, `{heavy,climber}_light.png` | Original hands and forearms of the two bodies with baked light, built by `art/first_person/` in Blender 5.3 | Project |
| `game/audio/gun/reload_{out,bolt}.wav`, `art/audio/src/reload_{out,bolt}.wav` (the cuts) | `art/sounds/build_military.js`: synthesized seat over cuts from `gunreload1.wav` (out) and `assaultriflereload1_0.wav` (bolt), [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds) | CC0 1.0 |
| `game/audio/gun/reload_in.wav`, `art/audio/src/reload_in.wav` (the cut) | Same script, over a cut from `clipload1.wav`, [Gun reload sound effects](https://opengameart.org/content/gun-reload-sound-effects) | CC0 1.0 |
| `game/audio/gun/{shot_*,remote_*,shot_tail,impact_*,sniper_{1,2},sniper_remote_*,pistol_{1,2,3},pistol_remote_*,casing_*,knife_{1,2,3},knife_armour_*,knife_wall_*,knife_heavy_armour_*,knife_heavy_wall_*}.wav` | Synthesized by `art/sounds/build_military.js`, no recordings | Project |
| `game/audio/feedback/{hit_*,headshot,eliminated,knife_heavy_kill,hurt,death,own_death,respawn,step_*,jump,land,catch,scrape,dash,leap}.wav` | Same script | Project |
| `game/audio/climber/{claw_*,servo_*,reach,snap_back,transfer_hit,release,settle,corner,mantle}.wav`, `game/audio/jetpack/{thud,sputter,cough,recharge,shift}.wav`, `game/audio/{claw,ui}/*.wav` | Same script | Project |
| `game/audio/feedback/{ignite,hover,boost}.wav`, `game/audio/jetpack/{cutout,brake_loop}.wav`, `game/audio/climber/pull_loop.wav` | Synthesized by `art/sounds/build_rigs.js`, no recordings | Project |
| `game/audio/gun/{sniper_mag_*,sniper_bolt_*,pistol_mag_*,pistol_slide,switch_*}.wav` | Synthesized by `art/sounds/build_weapons.js`, no recordings | Project |
| `game/audio/gun/{rifle,sniper,pistol,knife}_{unfold,lock}.wav`, `rifle_{stock_lock,barrel_lock,magazine_seat}.wav`, `sniper_{magazine_seat,barrel_lock,scope_lock,bipod_lock}.wav`, `pistol_slide_snap.wav`, `knife_segment_*.wav`, `knife_heavy_{windup,thrust,remote}_*.wav` | Synthesized by `art/sounds/build_assembly.js`, no recordings | Project |
| `game/audio/environment/*.wav`, `game/audio/climber/{hang_load_*,hang_creak,hang_drop}.wav`, `game/audio/gun/{knife_idle,knife_charge_*,knife_heavy_charge,knife_discharge_*,knife_heavy_discharge_*}.wav` | Synthesized by `art/sounds/build_places.js`, no recordings | Project |

Rebuild the rifle, hands and forearms: see `art/first_person/README.md`
Old gun sounds (replaced; do not rerun over the new ones): `node art/rifle/build_sounds.js <downloads> game/audio/gun art/rifle/wav.js`

### Cyborg bodies (`game/player/body/`)

| Files | Source | License |
| --- | --- | --- |
| `{heavy,climber}.res`, `*_shell.res`, `{heavy,climber}_light.png` | Original models and baked light, built by `art/cyborg/` in Blender 5.3. No downloaded geometry | Project |
| `rifle.res`, `arms.res`, `arms_shell.res`, `flames.res` | Merged from `game/combat/rifle/rifle.glb` and `game/player/climber_arms/climber_arms.glb`, flames original, by `art/cyborg/make_bodies.gd` | Project |

Rebuild: see `art/cyborg/README.md`.
