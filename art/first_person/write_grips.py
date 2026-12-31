"""Writes game/combat/rifle/grips.gd from grips/*.json, the solver's results. Plain Python or blender -b -P."""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
vec = lambda v, n: "Vector3(%s)" % ", ".join("%.*f" % (n, x) for x in v)
grips = {n: json.load(open(f"{HERE}/grips/{n}.json")) for n in ("TRIGGER", "HIP_GRIP", "HANDGUARD", "MAGAZINE", "HANDLE")}
out = ["extends RefCounted", "## Where the hands close on the rifle, in its own space: a wrist (+Y to the fingertips, +Z out of the back of the",
       "## hand) and the curl of every finger joint, index to thumb. First-person arms and bodies share these.",
       "## Written by art/first_person/write_grips.py from the contact solver.", "",
       "const RIGHT_THUMB_SPLAY := %.2f" % grips["TRIGGER"]["splay"], ""]
for n, d in grips.items():
    w = d["wrist"]
    out.append("const %s: Array[Vector3] = [%s]" % (n, ", ".join(vec(c, 3) for c in d["curls"])))
    out.append("const %s_WRIST := Transform3D(%s, %s)" % (n, ", ".join(vec([w[r][c] for r in range(3)], 6) for c in range(3)), vec([w[r][3] for r in range(3)], 4)))
open(HERE + "/../../game/combat/rifle/grips.gd", "w", newline="\n").write("\n".join(out) + "\n")
print("grips written")
