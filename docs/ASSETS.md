# Assets and licenses

Every file that did not start as code in this repository is listed here with its source and license.

| Files | Source | License |
| --- | --- | --- |
| `game/combat/rifle/rifle.glb`, `rifle_light.png`, `grips.gd` | Original model, baked light and solved grips, built by `art/first_person/` in Blender 5.3. No downloaded source files. | Project |
| `game/combat/hands/{heavy,climber}_{left,right}.res`, `{heavy,climber}_light.png` | Original hands and forearms of the two bodies with baked light, built by `art/first_person/` in Blender 5.3 | Project |
| `game/audio/gun/{shot_*,remote_*,shot_tail,impact_*}.wav`, `game/audio/feedback/{hit_*,headshot,eliminated}.wav` | Synthesized by `art/audio/build_sounds.py` | Project |
| `game/audio/gun/reload_out.wav`, `reload_bolt.wav` | `art/audio/build_sounds.py`: synthesized low clunk over cuts (`art/audio/src`) from `gunreload1.wav` and `assaultriflereload1_0.wav`, [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds) | CC0 1.0 |
| `game/audio/gun/reload_in.wav` | Same script, over a cut from `clipload1.wav`, [Gun reload sound effects](https://opengameart.org/content/gun-reload-sound-effects) | CC0 1.0 |
| Earlier `hit_*`/`eliminated` (replaced) | Struck-metal synthesis by `node art/sounds/build_hits.js <folder containing source WAVs>`, layered with `gunreload1.wav` and `assaultriflereload1_0.wav` from [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds) and `clipload1.wav` from [Gun reload sound effects](https://opengameart.org/content/gun-reload-sound-effects) | Project synthesis with CC0 1.0 source samples |
| `game/audio/feedback/{step_*,hurt,jump,land,catch,scrape,dash,leap,start,ignite}.wav` | Layered and synthesized by `node art/sounds/build_feedback.js <folder containing source WAVs>`. Source layers: `gunreload1.wav` and `assaultriflereload1_0.wav` from [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds), and `clipload1.wav` from [Gun reload sound effects](https://opengameart.org/content/gun-reload-sound-effects). | Project synthesis with CC0 1.0 source samples |
| `game/audio/feedback/{hover,boost}.wav` | Synthesized by `art/sounds/build_feedback.js` | Project |

Rebuild the rifle, hands and forearms: see `art/first_person/README.md`
Old gun sounds (replaced; do not rerun over the new ones): `node art/rifle/build_sounds.js <downloads> game/audio/gun art/rifle/wav.js`

### Cyborg bodies (`game/player/body/`)

| Files | Source | License |
| --- | --- | --- |
| `{heavy,climber}.res`, `*_shell.res`, `{heavy,climber}_light.png` | Original models and baked light, built by `art/cyborg/` in Blender 5.3. No downloaded geometry | Project |
| `rifle.res`, `arms.res`, `arms_shell.res`, `flames.res` | Merged from `game/combat/rifle/rifle.glb` and `game/player/climber_arms/climber_arms.glb`, flames original, by `art/cyborg/make_bodies.gd` | Project |

Rebuild: see `art/cyborg/README.md`.
