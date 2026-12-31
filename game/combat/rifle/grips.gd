extends RefCounted
## Where the hands close on the rifle, in its own space: a wrist (+Y to the fingertips, +Z out of the back of the
## hand) and the curl of every finger joint, index to thumb. First-person arms and bodies share these.
## Written by art/first_person/write_grips.py from the contact solver.

const RIGHT_THUMB_SPLAY := 0.90

const TRIGGER: Array[Vector3] = [Vector3(0.574, 0.000, 0.000), Vector3(1.060, 0.863, 0.771), Vector3(1.131, 0.558, 0.973), Vector3(0.858, 0.493, 0.714), Vector3(0.091, 0.000, 0.000)]
const TRIGGER_WRIST := Transform3D(Vector3(0.027669, -0.979592, 0.199085), Vector3(0.138071, -0.193507, -0.971335), Vector3(0.990036, 0.054364, 0.129899), Vector3(0.0324, -0.0762, 0.1745))
const HIP_GRIP: Array[Vector3] = [Vector3(-0.156, 0.500, 0.180), Vector3(0.204, 0.973, 0.993), Vector3(0.971, 0.733, 0.791), Vector3(1.400, 0.228, 0.398), Vector3(0.736, 0.313, 1.023)]
const HIP_GRIP_WRIST := Transform3D(Vector3(-0.474130, 0.564159, -0.675962), Vector3(0.621410, -0.329471, -0.710843), Vector3(-0.623739, -0.757082, -0.194362), Vector3(-0.0580, -0.0147, -0.1804))
const HANDGUARD: Array[Vector3] = [Vector3(0.505, 0.889, 0.206), Vector3(0.906, 0.586, 0.570), Vector3(1.218, 0.183, 0.509), Vector3(1.251, 0.207, 0.113), Vector3(-0.281, 0.000, 0.622)]
const HANDGUARD_WRIST := Transform3D(Vector3(-0.365123, 0.017487, -0.930795), Vector3(0.922700, 0.139681, -0.359324), Vector3(0.123731, -0.990042, -0.067136), Vector3(-0.0398, -0.0470, -0.2448))
const MAGAZINE: Array[Vector3] = [Vector3(-0.184, 0.739, 1.016), Vector3(-0.022, 0.988, 1.114), Vector3(-0.026, 0.858, 0.849), Vector3(-0.012, 0.000, 0.450), Vector3(-0.042, 0.000, 0.000)]
const MAGAZINE_WRIST := Transform3D(Vector3(0.089228, 0.957305, 0.274963), Vector3(0.152043, 0.259738, -0.953635), Vector3(-0.984338, 0.126897, -0.122375), Vector3(-0.0391, -0.1820, 0.0023))
const HANDLE: Array[Vector3] = [Vector3(0.519, 1.378, 0.972), Vector3(0.565, 1.619, 0.903), Vector3(0.711, 1.316, 0.887), Vector3(0.855, 1.106, 0.808), Vector3(0.389, 0.604, 0.506)]
const HANDLE_WRIST := Transform3D(Vector3(-0.028831, 0.884121, 0.466368), Vector3(0.021603, 0.467004, -0.883991), Vector3(-0.999351, -0.015411, -0.032564), Vector3(-0.0770, -0.0391, -0.0451))
