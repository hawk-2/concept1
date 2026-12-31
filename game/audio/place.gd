extends RefCounted
## The environment of the match, as the sound knows it. gun_audio.gd's set_environment() sets it;
## move_audio.gd reads it for its claws.

# Per map id: the ambience loop, the rifle's tail and the single slap after a claw or a shot.
const SOUNDS := {
	&"concrete": {&"bed": preload("res://audio/environment/concrete_bed.wav"),
		&"tail": preload("res://audio/environment/concrete_tail.wav"),
		&"slap": preload("res://audio/environment/concrete_slap.wav")},
	&"grid": {&"bed": preload("res://audio/environment/grid_bed.wav"),
		&"tail": preload("res://audio/environment/grid_tail.wav"),
		&"slap": preload("res://audio/environment/grid_slap.wav")},
}

static var current := &"" # empty on every other map: no bed and no reflections
