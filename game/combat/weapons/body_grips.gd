extends RefCounted
## Grip points of the third-person meshes (<name>_body.res), for whoever puts them in the body's hands.
## Each mesh is in the space of its first-person model, like player/body/rifle.res: -Z is forward.
## A wrist is +Y to the fingertips, +Z out of the back of the hand, as in combat/rifle/grips.gd.
## Light map: <name>_body_light.png. Only rifle, sniper and pistol have a magazine part (Rig.MAGAZINE).

const Grips = preload("res://combat/rifle/grips.gd")

# Right hand on the trigger grip: the rifle's wrist fits all three guns.
const RIGHT := Grips.TRIGGER_WRIST
const RIFLE_LEFT := Grips.HIP_GRIP_WRIST
const SNIPER_LEFT := Transform3D(Grips.HANDGUARD_WRIST.basis, Grips.HANDGUARD_WRIST.origin + Vector3(-0.019, -0.020, -0.041))
const PISTOL_LEFT := Transform3D(Grips.HIP_GRIP_WRIST.basis, Vector3(-0.049, -0.079, 0.177))
# Knife: right hand only, fingers across the handle (curls: Grips.HANDLE), thumb toward the blade.
const KNIFE_RIGHT := Transform3D(Vector3(0, 0, 1), Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0.028, 0.060, 0.050))

# The same in reverse grip: the blade leaves the little finger's side, edge to the knuckles, thumb toward the pommel.
const KNIFE_REVERSE_RIGHT := Transform3D(Vector3(0, 0, -1), Vector3(0, -1, 0), Vector3(-1, 0, 0), Vector3(-0.028, 0.060, 0.050))

# Muzzle ends; the rifle's is rifle_view.gd MUZZLE.
const SNIPER_MUZZLE := Vector3(0.0, 0.013, -0.952)
const PISTOL_MUZZLE := Vector3(0.0, 0.030, -0.184)
