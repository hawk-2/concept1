extends RefCounted
## Which set of bodies and back arms is drawn. Set PLATED to false for the first, slimmer set.

const PLATED := true

## Starts as PLATED; the comparison pictures switch it to show both.
static var plated := PLATED

const BODY := "res://player/body/"
const ARMS := "res://player/climber_arms/climber_arms.glb"
const ARMS_PLATED := "res://player/climber_arms/climber_arms_plated.glb"
## The files of the body folder that each set has its own copy of.
const OWN := ["heavy.res", "heavy_shell.res", "heavy_light.png", "climber.res", "climber_shell.res", "climber_light.png",
	"arms.res", "arms_shell.res"]


static func path(file: String) -> String:
	if file.begins_with("res://"):
		return file
	return BODY + ("plated/" if plated and file in OWN else "") + file


static func arms() -> String:
	return ARMS_PLATED if plated else ARMS
