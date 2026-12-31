extends RefCounted

const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.0
const BODY_RADIUS := 0.35
# Shots test a more generous capsule than the one that touches walls.
const HIT_RADIUS := 0.55
const HIT_PADDING := 0.1 # extra height above the head and below the feet
const STAND_EYE := 1.6
const CROUCH_EYE := 0.8
# The jetpack on foot, and steering in the air with its engine off.
const GROUND_SPEED := 6.6
const GROUND_CROUCH_SPEED := 3.6
# The climber on foot where its claws cannot hold, in the air, and crouched. On any floor they can hold it
# goes at CLIMB_SPEED, in pulls, exactly as on a wall.
const CLIMBER_FOOT_SPEED := 7.734375
const CLIMBER_CROUCH_SPEED := 4.21875
# Gravity rises with the square of the speed-up, so jumps keep their height.
const JUMP_SPEED := 7.5
const GRAVITY := 31.5
const PITCH_LIMIT := deg_to_rad(89.0)

const DOUBLE_TAP_WINDOW := 0.32
const FLIGHT_SPEED := 11.0
# Flying sideways to the view raises the level top speed by up to this share: all of it for a pure strafe, half
# on a diagonal, none straight ahead or back. It builds and fades over the ramp. Vertical speed is untouched.
const FLIGHT_STRAFE_BONUS := 0.15
const FLIGHT_STRAFE_RAMP := 0.3 # seconds from none to all of it
const FLIGHT_RISE_SPEED := 9.0
const FLIGHT_DESCEND_SPEED := 11.0
const BOOST_SPEED := 19.5
const BOOST_RISE_SPEED := 13.0
const BOOST_DESCEND_SPEED := 18.0
const BOOST_KICK := 2.0
const FLIGHT_ACCELERATION := 45.0 # thrust along the way it is already going, or from rest
# The jetpack is heavy: asking for a new direction first sheds the old speed at FLIGHT_TURN_BRAKE, and thrust
# the new way only builds once the old speed is under FLIGHT_TURN_SPEED. Applies to level and vertical motion.
const FLIGHT_TURN_BRAKE := 26.0
const FLIGHT_TURN_SPEED := 3.0
const FLIGHT_TURN_ANGLE := deg_to_rad(50.0) # a wish this far off the motion counts as a new direction
const BOOST_ACCELERATION := 45.0 # from cruise to full boost in about 0.15 s, after the kick
const FLIGHT_GLIDE_DECELERATION := 32.0
# Dead stick: cutting the engine leaves the body its level speed (see THROW_SPEED) and this much of its rise. Lit
# again, the engine takes a body faster than its cruise back to it only this slowly while the keys hold the way.
const CUT_RISE_KEEP := 5.0
const FLIGHT_OVERSPEED_FADE := 8.0
# Touch and go: a jetpack landing faster than it walks skids on its steel feet, and a jump out of the skid leaves
# at the speed of that moment. Space pressed this shortly before the touch counts too. The skid adds no speed, but
# the tank fills through it with no delay and this many times as fast.
const SKID_FADE := 10.0 # keys along the skid
const SKID_BRAKE := 26.0 # no keys, or keys against or across it
const SKID_MARGIN := 0.5 # this much over walking speed is a fast landing
const SKID_REFUEL := 2.0
const HOP_EARLY := 0.15
# Steam turn: what the turn brake sheds winds the turbine, and it comes back as thrust the new way: stronger, and to
# above cruise for a moment. Holding a direction through the brake keeps the pressure; letting go of the keys vents it.
const STEAM_FULL := 8.0 # m/s shed for full pressure
const STEAM_ACCELERATION := 90.0 # at full pressure, in place of FLIGHT_ACCELERATION
const STEAM_SPEED := 4.0 # over the top speed, at full pressure
const STEAM_TIME := 0.45
# Slam skid: descend held at the touch, with a direction, turns this share of the falling speed above SLAM_FALL into
# level speed that way, up to SLAM_SPEED in all. The skid (and a hop out of it) carries it on.
const SLAM_SHARE := 0.5
const SLAM_FALL := 8.0
const SLAM_SPEED := 17.0
# Running light: fuel has mass. Every thrust and brake of the engine grows by up to this share as the tank empties;
# the top speeds stay.
const LIGHT_BONUS := 0.35
# Dead-stick shot: with the engine off and the feet off the floor nothing holds the machine against its own gun, and
# each shot pushes it away from the aim. Level speed up to THROW_SPEED; upwards never past SHOT_PUSH_RISE.
const SHOT_PUSH := {Weapon.SNIPER: 7.0, Weapon.PISTOL: 1.0, Weapon.RIFLE: 0.45} # m/s a shot
const SHOT_PUSH_RISE := 3.0
# Piton: a heavy knife stab that lands in a wall in flight pins the machine there with its engine off. The tank fills
# at once; Space kicks off, Shift or another weapon lets go, and after PITON_TIME the blade slips.
const PITON_TIME := 1.0
const PITON_REST := 3.0 # from leaving the wall to the next pin
const PITON_KICK := 12.0 # level, the way the keys point, off the wall without any
const PITON_KICK_RISE := 5.0
const PITON_MAX_NORMAL_Y := 0.5 # walls and undersides, no floors
# Late burn: lit while falling faster than FLIGHT_DESCEND_SPEED the engine brakes this hard until it is under it, and
# what it sheds there winds the turbine like a turn does: with a direction held, the kick follows the arrest.
const LATE_BURN_BRAKE := 45.0
const BOOST_RELEASE_DECELERATION := 36.0
const FLIGHT_VERTICAL_ACCELERATION := 60.0
const FLIGHT_VERTICAL_DECELERATION := 52.0
const BOOST_DURATION := 2.0
const BOOST_RECHARGE := 3.0

# The jetpack has no booster. Thrust burns a tank; the tank refills only while standing on a surface.
# An empty tank drops the body: it falls and steers like a jump until it lands.
# jetpack.fuel stays the 0..1 gauge the HUD, the sounds and the net state already read; jetpack.boosting stays false.
# Player.flight_ceiling (metres, set by the match from the arena layout's JET_CEILING) caps the jetpack's height:
# upward thrust fades to nothing over the last FLIGHT_CEILING_FADE metres below it.
const FLIGHT_FUEL_TIME := 4.0 # seconds off the ground on one tank
const FLIGHT_REFUEL_TIME := 2.3 # empty to full, whenever the engine is off
const FLIGHT_START_FUEL := 0.15 # share of a tank needed to start the engine in the air
const FLIGHT_REFUEL_DELAY := 0.25 # after landing, before the refill starts
const FLIGHT_CEILING_DEFAULT := 1000.0 # no height limit: the arena's own ceiling is the only one
const FLIGHT_CEILING_FADE := 2.0

const CLIMBABLE_LAYER := 1
const CLIMB_SPEED := 14.0625 # the average; the body moves in pulls, see CLIMB_PULL
const WALL_GRAB_REACH := 1.2
const WALL_MAX_NORMAL_Y := 0.26
# Wall to body centre. The arms hold the body off the wall: a gap of 0.40 m.
const WALL_STANDOFF := 0.75
const WALL_GRAB_DIRECTIONS := 16
const WALL_TRACK_REACH := WALL_STANDOFF + 0.20
const WALL_CORNER_INSET := 0.12
const WALL_MANTLE_RISE := 1.10
const WALL_MANTLE_INSET := BODY_RADIUS + 0.08
const WALL_CLEARANCE := 0.025
const TRANSFER_REACH := 10.8
const TRANSFER_SPEED := 18.0
# The arms move the body. A transfer runs in phases: the arms shoot out to the far wall, the claws
# bite, the arms pull the body in, and it settles with a short heavy stop. The body stays where it
# is until a claw holds. Climbing moves in pulls: each planted claw gives a surge that eases off.
# Player fields that carry this to the arms, the sound and the opponent (net state "arm_at", "arm"):
#   arm_target: Vector3  where the claws reach during a transfer, Vector3.ZERO when none
#   arm_phase: int       0 none, 1 reach, 2 bite, 3 pull, 4 settle
#   pull_count: int      rises by one each time a climbing claw plants (wraps at 4096)
# "arm" packs them as arm_phase + pull_count * 8.
const TRANSFER_ARM_TIME := 0.12 # reach, for the full TRANSFER_REACH; shorter reaches take less
const TRANSFER_BITE_TIME := 0.06
const TRANSFER_PULL_ACCELERATION := 160.0 # up to TRANSFER_SPEED
const TRANSFER_SETTLE_TIME := 0.10
const TRANSFER_SNAP_BACK_TIME := 0.10 # the arms come back when nothing can be reached
const CLIMB_PULL_PERIOD := 0.64 / 3.0 # seconds between claw plants at full climbing input: 3 m a pull
const CLIMB_PULL_PEAK := 1.7 # speed right after a plant, as a share of CLIMB_SPEED
const CLIMB_PULL_LOW := 0.4 # speed just before the next plant
# The machine's weight: a pull from rest starts at this share of its speed and is at full strength after the
# rise; with the keys let go the body runs out from at most CLIMB_SPEED, about 0.4 m.
const CLIMB_HEAVE_START := 0.45
const CLIMB_HEAVE_RISE := 0.1
const CLIMB_STOP_TIME := 0.06
const CLIMB_PULL_DELAY := 0.04 # at most this long from input to the first plant
# The long reach. Holding the grab key sends one claw out along the aim, left and right in turn. It latches on
# any surface the body can hold and reels the body in, key down or not; only a new tap of the key lets go early.
const LONG_REACH_HOLD := 0.13 # seconds the key is held before the claw goes; let go sooner it is a tap, a normal reach
const LONG_REACH := 35.0
const LONG_CLAW_SPEED := 60.0
const LONG_BITE_TIME := 0.06
const LONG_REEL_SPEED := 24.0
const LONG_REEL_ACCELERATION := 120.0
const LONG_RETRACT_SPEED := 90.0
# Over the last metres the reel eases from full speed down to this: a clamp, not a slam.
const LONG_CLAMP_DISTANCE := 1.5
const LONG_CLAMP_SPEED := 4.0
const LONG_REEL_LIMIT := 4.0 # seconds; a pull still under way takes the nearest hold
# Loaded winch: S held when the claw bites, on a floor, a wall or a deck, braces the body against the cable. It
# stays put while the winch winds up; letting go of S, or the winch slipping, sends it off faster.
const WINCH_FULL := 0.6 # seconds to a full load
const WINCH_SLIP := 1.2 # it goes by itself
const WINCH_SPEED := 32.0 # top speed at a full load, easing back to LONG_REEL_SPEED
const WINCH_FADE := 6.0
const WINCH_THROW := 26.0 # the most a let-go reel keeps
# Mass keeps its speed on both rigs: after a floor jump, a wall jump, a dash, a deck, a let-go reel or an engine
# that stops. How much of it at most (a reel keeps all of its own), and how fast it fades towards foot speed.
const THROW_SPEED := 17.0
const DROP_THROW_TIME := 0.15 # letting go of a deck this soon after climbing along it still throws the body
const DRIFT_FADE := 5.0 # with the keys, or none, along it
const DRIFT_BRAKE := 26.0 # with the keys against or across it
# Plant jump: the arms pull hardest just after a claw bites. A jump off a floor, or letting go of a deck, this soon
# after a plant with the arms at full strength leaves faster; at any other moment it is the ordinary jump.
const PLANT_JUMP_WINDOW := 0.135
const PLANT_JUMP_SPEED := 16.875 # 1.2 times CLIMB_SPEED
const PLANT_JUMP_LIMIT := 18.0 # also with a light weapon
# Lip vault: Space while the arms haul the body over a roof edge throws it on over the roof, at CLIMB_SPEED and with
# this much rise. Before, it leapt back off the wall.
const VAULT_RISE := 5.0
# Hot corner: a dash along an underside that runs out at the lip whips round it this quickly, and the climb up the side
# goes on at full strength.
const HOT_CORNER_TIME := 0.20
# Ratchet swing: S pressed in the pull locks the drum while the claw holds something overhead. The cable takes in slack
# but pays none out, so the body flies on, falls into the cable and is whipped round. Letting go of S pulls again.
const SWING_ABOVE := 3.0 # the claw must be this far over the shoulders
const SWING_LOSS := 0.1 # of the speed, when the cable catches
const SWING_SPEED := 26.0
const SWING_LIMIT := 3.0 # seconds
# A claw away from the body can be shot. Damage to it never touches health; at CLAW_BREAK the reach breaks.
const CLAW_HEAD_RADIUS := 0.4
const CLAW_ARM_RADIUS := 0.12
const CLAW_BREAK := 100
const CLAW_BREAK_KEEP := 1.0 / 3.0 # share of the speed kept
const CLAW_LOCK := 1.5 # no reach of either kind after a break
const CLAW_BROKEN_TIME := 0.4 # the broken claw is seen coming home this long
const WALL_LAUNCH_SPEED := 15.0
const WALL_LAUNCH_DURATION := 0.23
const WALL_DASH_SPEED := 20.25 # well above climbing, also with a knife in hand; 8.1 m in all
const WALL_DASH_DURATION := 0.4
const WALL_DASH_OUTWARD_SPEED := 3.0
const DASH_RECHARGE := 0.8 # from the start of a wall or underside dash to the next; the arms have none
const WALL_DEPARTURE_GUARD := 0.30
# How far the body's center may slide past a wall's edge to look around it.
const WALL_PEEK := 0.5
# Feet hang this far below the lip after dropping off a ledge or grabbing near the top.
const WALL_LEDGE_DROP := 1.0
const WALL_INPUT_MIN := 0.15
# How much of the held direction must point around a corner before the body follows it.
const WALL_CORNER_INPUT := 0.25
const WALL_LEAN := deg_to_rad(10.0)

const MAGAZINE_SIZE := 30
const FIRE_INTERVAL := 0.1
const RELOAD_DURATION := 1.6
const SHOT_RANGE := 200.0
const ADS_BLEND_RATE := 16.0
const FLASH_DURATION := 0.05
# Recoil moves the real aim. The first shots climb most, then the pattern settles into a slow weave.
# About 9 degrees of climb over a magazine, with under 0.25 degrees of sideways drift.
const RECOIL_CLIMB := deg_to_rad(0.54)
const RECOIL_CLIMB_LATE := deg_to_rad(0.23)
const RECOIL_WEAVE := deg_to_rad(0.05)
const RECOIL_ADS := 0.75
const RECOIL_HOLD := 0.13 # after the last shot, before the aim settles back
const RECOIL_RETURN := deg_to_rad(14.0) # per second
const RECOIL_RESET := 0.30 # a pause this long starts the pattern over
# Hip fire scatters inside a cone of this half angle. Sights are exact.
const SPREAD_BASE := deg_to_rad(0.6)
const SPREAD_MAX := deg_to_rad(1.1) # moving or a long burst
# The head zone: a narrow upright segment at the top of the hit capsule, around the helmet.
const HEAD_LOW := 0.30 # below standing or crouched height
const HEAD_HIGH := 0.08 # above it
const HEAD_RADIUS := 0.22
# Getting hit flinches the real aim up and to one side, then puts it back.
const FLINCH_HEAD := deg_to_rad(1.8)
const FLINCH_BODY := deg_to_rad(0.25)
const FLINCH_ADS := 0.6
const FLINCH_REPEAT := 0.5 # for hits within FLINCH_MEMORY of the last
const FLINCH_MEMORY := 0.6
const FLINCH_RISE := 0.04
const FLINCH_TIME := 0.25

# Valorant's scale: at sensitivity 1, one mouse count turns the view 0.07 degrees.
const DEGREES_PER_COUNT := 0.07
const MOUSE_SENS := 0.4
const ADS_SENS_MULT := 0.65
const FOV := 80.0
const ADS_FOV := 58.0
const REMOTE_BLEND_RATE := 18.0
const REMOTE_SNAP_DISTANCE := 8.0

const LEVEL_MASK := 1 | 2
const PLAYER_LAYER := 4
const SHOT_MASK := LEVEL_MASK | PLAYER_LAYER

# Weapons. A player carries one primary (rifle or sniper), the pistol and the knife.
# PlayerCommand.weapon asks for a slot: 0 primary, 1 pistol, 2 knife, -1 no change.
# The rifle's own numbers above (MAGAZINE_SIZE, FIRE_INTERVAL, RELOAD_DURATION) stay the source for the rifle.
enum Weapon { RIFLE, SNIPER, PISTOL, KNIFE, KNIFE_HEAVY }
# "speed" scales every top speed (walking, flying, climbing, not transfers or dashes) while that weapon is held.
const WEAPONS := {
	Weapon.RIFLE: {"name": "rifle", "speed": 1.0, "damage": 13, "head": 25, "interval": FIRE_INTERVAL, "magazine": MAGAZINE_SIZE,
		"reload": RELOAD_DURATION, "auto": true, "range": SHOT_RANGE, "draw": 0.70},
	# Two to the head or three to the body; the bolt is slow and heavy.
	Weapon.SNIPER: {"name": "sniper", "speed": 0.9, "damage": 50, "head": 100, "interval": 1.2, "magazine": 5,
		"reload": 2.6, "auto": false, "range": SHOT_RANGE, "draw": 0.85},
	Weapon.PISTOL: {"name": "pistol", "speed": 1.08, "damage": 20, "head": 40, "interval": 0.16, "magazine": 12,
		"reload": 1.2, "auto": false, "range": SHOT_RANGE, "draw": 0.40},
	# No ammunition. The slash lands a little after the press.
	Weapon.KNIFE: {"name": "knife", "speed": 1.18, "damage": 75, "head": 75, "interval": 0.55, "magazine": 0,
		"reload": 0.0, "auto": false, "range": 2.4, "draw": 0.40},
	# The knife's second attack (the aim button while the knife is held): slow, and it kills outright from behind.
	# Not a carried weapon: it shares the knife's slot and model. "back" is the damage when it lands in the victim's back,
	# meaning the attacker stands within KNIFE_BACK_ANGLE of straight behind the victim's facing.
	Weapon.KNIFE_HEAVY: {"name": "knife_heavy", "speed": 1.18, "damage": 100, "head": 100, "back": 150, "interval": 1.10, "magazine": 0,
		"reload": 0.0, "auto": false, "range": 2.4, "draw": 0.40},
}
const KNIFE_HIT_DELAY := 0.12
const KNIFE_HEAVY_HIT_DELAY := 0.30 # the heavy swing winds up before it lands
const KNIFE_BACK_ANGLE := deg_to_rad(60.0)
const SNIPER_ADS_FOV := 22.0
const SNIPER_HIP_SPREAD := deg_to_rad(3.0) # the sniper is only exact through the scope
