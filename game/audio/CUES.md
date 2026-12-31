# Rig and weapon cues

Files are under `res://audio/`, ending `.wav`. "State" means MoveAudio derives it from the player.

## Where a sound is heard from (`spatial.gd`)
Your own sounds are flat (centred). Everything from the opponent or the world is an `AudioStreamPlayer3D` at its
source, panned at full width, thinned by inverse distance. What a stereo pan cannot tell is a filter bus, chosen
when a cue starts (running loops: every 0.1 s):

| Bus | When | Filter |
|---|---|---|
| Blocked | level geometry between the camera and the source | low-pass 900 Hz, -4 dB |
| Behind | more than 100 degrees off straight ahead | low-pass 950 Hz, steep |
| Below | more than 25 degrees under | low-pass 520 Hz, +3 dB |
| Above | more than 25 degrees over | high-pass 500 Hz, +7 dB |

Hurt stays a left/right pan made from the server's angle, muffled when the shot came from behind.

## The opponent's hands and the long claw (`feedback/move_audio.gd`)
The match voices only their shots, so their switch, draw and reload are read off the body (`weapon`, FLAG_RELOAD).
Their sniper's bolt follows the shot in gun_audio.gd. Their going down is feedback/death.

The long claw is read from `claw_phase(side)` and `claw_tip(side)` (side 0 or 1) on `player.wall_climber`, else on the
player; nothing happens until one has them. A phase may be a name or its number: idle, flying, latched, reeling,
retracting, broken. Fire (claw/fire, cable_loop while flying), latch (claw/latch), reel in (claw/reel_loop), miss
(flying to retracting: claw/miss), break (claw/break). The opponent's are at the claw tip, yours flat.

## Menus, death and return
| Cue | File | Trigger |
|---|---|---|
| Menu move, confirm, back | ui/{move,confirm,back} | ui_audio.gd: any button; needs `attach(get_tree())` in main.gd |
| Own death | feedback/own_death | state: not alive (move_audio.gd); the opponent's is feedback/death |
| Respawn | feedback/respawn | state: alive again after a death |

## Jetpack (`feedback/move_audio.gd`)
| Cue | File | Trigger |
|---|---|---|
| Ignite | feedback/ignite | state: boost begins |
| Start | feedback/ignite | state: flight begins |
| Engine loop | feedback/hover | state: flying, and only then; pitch and level follow speed; in 0.08 s, out 0.15 s |
| Afterburner loop | feedback/boost | state: boosting |
| Brake loop | jetpack/brake_loop | state: `jetpack.braking` while flying (own player); the engine dips 4 dB and sags in pitch under it |
| Cut-out | jetpack/cutout | state: flight ends or death |
| Booster shift | jetpack/shift | call `booster_shift()` |
| Empty | jetpack/sputter | state: boost stops with no fuel |
| Refused start | jetpack/cough | state: `jetpack.refused` rises (own player) |
| Recharged | jetpack/recharge | state: fuel full again (own player) |
| Heavy landing | jetpack/thud | state: landing, scaled by fall speed |

## Climber
| Cue | File | Trigger |
|---|---|---|
| Claw strike | climber/claw_{brick,concrete,steel}_{0,1,2} | call `claw_strike()`; else every 2.6 m climbed |
| Arm servo | climber/servo_{0,1,2} | follows each strike |
| Reach | climber/reach | call `arm_reach()` |
| Impact | climber/transfer_hit | end of a reach, or a fast strike during one |
| Pull strain | climber/pull_loop | call `transfer_pull()` |
| Settle | climber/settle | call `transfer_settle()`, or state: arrival |
| Snap-back | climber/snap_back | call `arm_snap_back()`, or a transfer that finds nothing |
| Release | climber/release | state: leaving a wall |
| Scrape | feedback/scrape | state: sliding |
| Wall jump / dash | feedback/leap, feedback/dash | state: transfer begins |
| Corner, mantle | climber/corner, climber/mantle | state |
| Catch | feedback/catch | state: grabbing a wall |
| Headshot | feedback/headshot | hit_audio.gd |

## Hanging under a deck or ceiling
State: `player.mode == WALL` and `player.wall_n.y < -0.7`. Both are already published; no call is needed, and
`claw_strike()` is used as on a wall.

| Cue | File | Trigger |
|---|---|---|
| Load onto the claws | climber/hang_load_{0,1,2} | state: a deck is caught, reached or climbed round to |
| Strike overhead | the surface's claw, pitched down, with a hang_load | `claw_strike()` or the climbing stride while hung |
| Creak | climber/hang_creak | state: every 2.4 s hung without a strike |
| Drop | climber/hang_drop | state: hung, then in the air (replaces Release) |

A dash or leap from a deck sounds as from a wall. Nothing mantles from a ceiling.

## The powered knife
| Cue | File | Trigger |
|---|---|---|
| Idle hum | gun/knife_idle | state (move_audio.gd): own player, alive, knife in hand and drawn (`not carbine.is_switching()`) |
| Charge | gun/knife_charge_{1,2}, knife_heavy_charge | `fire_local()` and `fire_remote()` of either strike |
| Discharge | gun/knife_discharge_{1,2}, knife_heavy_discharge_{1,2} | `knife_hit()`; a wall takes 6 dB less |

The charge lies over the slash, or the heavy stab's wind-up and thrust; the discharge over the hit.

## Environments
`gun_audio.gd`: `set_environment(map_id)`, "concrete" or "grid"; any other name is silent and reflection-free.
It is kept in `place.gd` for move_audio.gd and lasts until the next gun_audio.gd is ready. Files are under environment/.

| What | File | Trigger |
|---|---|---|
| Ambience | {concrete,grid}_bed | loops from the call, on Master |
| Gun tail | {concrete,grid}_tail | own shots: rifle (in place of shot_tail), sniper, pistol; after the last shot |
| Echo | {concrete,grid}_slap | an opponent's gunshot; the delay is in the file |
| Claw reflection | {concrete,grid}_slap | every claw strike |

One voice each plays these; there are no bus effects. Sounds here come from `art/sounds/build_places.js`.

## Weapons (`gun_audio.gd`; 0 rifle, 1 sniper, 2 pistol, 3 knife, 4 the knife's heavy stab)
| Call | Files (gun/) |
|---|---|
| `fire_local(weapon)` | shot_* + shot_tail, sniper_*, pistol_*, knife_* |
| `fire_local(KNIFE_HEAVY)` | knife_heavy_windup_* at the press; knife_heavy_thrust_* 70 ms before the blade lands |
| `fire_remote(at, weapon)` | remote_*, sniper_remote_*, pistol_remote_*, knife_*, knife_heavy_remote_* |
| `reload_step(index, 0)` | 0 reload_out, 1 reload_in, 2 reload_bolt |
| `reload_step(index, 1)` | 0 sniper_mag_out, 1 sniper_mag_in, 2 sniper_bolt_pull, 3 sniper_bolt_push |
| `reload_step(index, 2)` | 0 pistol_mag_out, 1 pistol_mag_in, 2 pistol_slide |
| `switch_weapon(weapon)` | switch_{rifle,sniper,pistol,knife}: the old weapon into its holster, over before the first piece moves |
| `draw_step(index, weapon)` | the pieces of the draw as they lock, in the order of `Assembly.SOUNDS` (combat/weapons/assembly.gd), each called at its moment |
| `knife_hit(at, armour)` | knife_armour_*, knife_wall_*; within 0.4 s of a heavy stab: knife_heavy_armour_*, knife_heavy_wall_* |
| `casing(at)` | casing_*, heard 0.4 s after the call: call it at the bolt pull |
| `impact(at)` | impact_* |

The pieces of a draw, by weapon and index:

| Weapon | 0 | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|
| Rifle | rifle_unfold | rifle_stock_lock | rifle_barrel_lock | rifle_magazine_seat | rifle_lock | |
| Sniper | sniper_unfold | sniper_magazine_seat | sniper_barrel_lock | sniper_scope_lock | sniper_bipod_lock | sniper_lock |
| Pistol | pistol_unfold | pistol_slide_snap | pistol_lock | | | |
| Knife | knife_unfold | knife_segment_1 | knife_segment_2 | knife_segment_3 | knife_lock | |

The knife's hum rises a step with each segment; every segment's hum outlasts the gap to the next, so it never drops out.

## Hit confirmation (`feedback/hit_audio.gd`)
| Cue | File | Trigger |
|---|---|---|
| Body hit | feedback/hit_{0..3} | call `hit()` |
| Headshot | feedback/headshot | call `headshot()` |
| Eliminated | feedback/eliminated | call `eliminated()` |
| Back-stab kill | feedback/knife_heavy_kill | `eliminated()` within 0.6 s of a heavy stab landing in a body |

## Calls the other libraries make

The arena's sound, in `game/match_scene.gd` `_ready`, straight after `add_child(_audio)`:

```gdscript
	_audio.set_environment(map)
```

The claws' surface there should follow the new maps (1 concrete, 2 steel):

```gdscript
	_surface = 1 if map == "concrete" else (2 if map == "grid" or map == "cyber" else 0)
```

The pieces of a draw are timed by the view, which knows where each piece is. In `combat/rifle_view.gd`:

```gdscript
var _draw_cue := 0 # draw sounds played since the weapon in hand began to put itself together
var _drawing := false # the weapon asked for is in hand and still putting itself together


# Each piece sounds as it locks, at the moments of Assembly.SOUNDS. The count starts over whenever the weapon
# asked for is newly the one in hand, so one asked back while still going away is not heard locking what it kept.
func _draw_audio(carbine) -> void:
	if not carbine.is_switching() or active_weapon != carbine.weapon:
		_drawing = false
		return
	var moments: Array = Assembly.SOUNDS[carbine.weapon]
	if not _drawing:
		_drawing = true
		_draw_cue = 0
		while _draw_cue < moments.size() and moments[_draw_cue][1] < assembled:
			_draw_cue += 1
	if carbine.audio == null:
		return
	while _draw_cue < moments.size() and assembled >= moments[_draw_cue][1]:
		carbine.audio.draw_step(_draw_cue, carbine.weapon)
		_draw_cue += 1
```

called from `update()` right after `_update_assembly(carbine, fresh)`. The stand-in for gun_audio.gd in
`tests/hands_test.gd` needs `draw_step` too (it need only record the call).

The heavy stab is told from the slash by its weapon number. In `combat/carbine.gd`, `_swing_knife`:

```gdscript
	if audio:
		audio.fire_local(kind) # the slash, or the stab's wind-up and thrust
```

The brake and the refused start are the jetpack's own; the sound reads them from `player/jetpack.gd`:

```gdscript
var refused: int # presses that could not start the engine in the air for lack of fuel; move_audio.gd coughs on each
var braking: bool: # level or vertical motion is shedding its speed before thrusting a new way
	get:
		return _braking or _braking_rise
```

`reset()` sets `refused = 0`, and `rig_step` counts one where the start is refused:

```gdscript
	if asked and not flying and fuel >= Tuning.FLIGHT_START_FUEL and not player.is_on_floor():
		flying = true
		_tap_remaining = 0.0
	elif cmd.jump_pressed and not flying and fuel < Tuning.FLIGHT_START_FUEL and not player.is_on_floor():
		refused += 1 # not the fuel to start: the sound coughs
```

Until then both read as absent: no brake is heard and no start coughs, and nothing else changes.
`tests/feedback_test.gd` counts the loop voices: with the brake there are four (`move._shots.size() + 4`); the knife's hum is a fifth, made when the knife is first in hand.

## Hearing ranges (metres; past them a cue from away is silent)
Bots hear by these. RANGES in move_audio.gd and, for the loops and guns, the constants named; audio_test checks this table.

| Cue | Range |
|---|---|
| STEP | 55 |
| JUMP | 55 |
| LAND | 65 |
| THUD | 80 |
| CATCH | 70 |
| SCRAPE | 60 |
| DASH | 90 |
| LEAP | 90 |
| START | 100 |
| IGNITE | 100 |
| CUTOUT | 90 |
| SHIFT | 70 |
| SPUTTER | 70 |
| RECHARGE | 30 |
| RELEASE | 65 |
| CORNER | 65 |
| MANTLE | 65 |
| REACH | 80 |
| SNAP_BACK | 80 |
| TRANSFER_HIT | 100 |
| SETTLE | 70 |
| SERVO | 60 |
| CLAW | 90 |
| COUGH | 60 |
| SLAP | 70 |
| LOAD | 80 |
| CREAK | 60 |
| HANG_DROP | 70 |
| RELOAD | 45 |
| SWITCH | 35 |
| DRAW | 35 |
| CLAW_FIRE | 100 |
| CLAW_LATCH | 100 |
| CABLE_BREAK | 110 |
| CLAW_MISS | 80 |
| COAST | 70 |
| SKID | 80 |
| KICK | 90 |
| CABLE_LET | 80 |
| SPARK | 70 |
| PITON | 80 |
| CABLE_CATCH | 80 |
| ENGINE (ENGINE_RANGE) | 110 |
| PULL (PULL_RANGE) | 80 |
| CABLE, REEL (CABLE_RANGE) | 90 |
| Death, respawn of the opponent | 100, 60 |
| Rifle, sniper, pistol shot | 260, 360, 200 |
| Knife slash, heavy stab | 28, 40 |
| Bullet impact, blade landing | 90, 40 |

## The movement techniques (`feedback/move_audio.gd`)
| Signal or state | Heard as |
|---|---|
| steam_kicked, late_burned, slammed, shot_pushed (quiet) | jetpack/brake_kick |
| skidded, then every 0.55 s while `skidding` | jetpack/skid |
| piton_struck, piton_left | jetpack/piton; brake_kick if kicked off, else climber/release |
| plant_jumped, vaulted, corner_whipped | feedback/leap, feedback/dash, feedback/dash |
| winch_load(), winch_released | claw/winch_loop rising with the load, claw/release |
| cable_caught | claw/cable_catch |
| claw_guarded | claw/guard (gun_audio.gd), in place of the knife sound |
| lightness() | the engine loop's pitch |

The signals fire on the own machine only. Of an opponent: a skid is told by ground speed, a kick by the boost flag,
a winding winch by a latched claw. Their piton, winch groan, cable catch, clang-free shots and turn brake are not heard.

## The opponent over you
While somebody else is heard moving inside their range, your own engine drops 5 dB and the ambience 6 dB.

## Levels as measured (RMS dBFS over the cue, straight ahead; "own" is yours, centred)
Your own movement is 11 dB under what it was; gunfire and hit confirmation are unchanged.

| Cue | own before | own now | theirs 15 m | 30 m | 50 m |
|---|---|---|---|---|---|
| Footstep | -39 | -50 | -31 | -41 | -59 |
| Heavy landing | -31 | -42 | -29 | -37 | -46 |
| Dash | -36 | -47 | -29 | -37 | -45 |
| Claw strike | -34 | -45 | -29 | -37 | -45 |
| Claw throw | -33 | -44 | -28 | -36 | -43 |
| Claw bite | -33 | -44 | -29 | -37 | -44 |
| Engine, cruising | -41 | -52 | -29 | -37 | -44 |
| Climber pull | -43 | -54 | -28 | -37 | -45 |
| Claw reel | -39 | -50 | -31 | -39 | -46 |
