"""Real arm meshes against the real rifle in every recorded frame: how deep parts pass through, and jumps between frames.

blender -b -P check_motion.py -- <recording.json> heavy|climber [millimetres to report]
"""
import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE]
import numpy as np
import field

path, kind = sys.argv[sys.argv.index("--") + 1:][:2]
LIMIT = float((sys.argv[sys.argv.index("--") + 1:] + ["1.0"])[2])
gun = field.fields()
hand = {k: np.unique(np.round(v[0], 6), axis=0) for k, v in field.load(kind + "_hand").items()}
rows = lambda r: np.concatenate([np.array(r, float).reshape(-1, 3, 4), np.broadcast_to((0.0, 0, 0, 1), (len(r), 1, 4))], 1)


def moved(z):
    m = np.broadcast_to(np.eye(4), (len(z), 4, 4)).copy()
    m[:, 2, 3] = z
    return m


bad = 0
for label, frames in json.load(open(path)).items():
    n = len(frames)
    view = rows([f["view"] for f in frames])
    joints = {k: rows([f["joints"][k] for f in frames]) for k in frames[0]["joints"]}
    at = {"Body": moved(np.zeros(n)), "Handle": moved(np.array([f["handle"] for f in frames])), "Magazine": rows([f["magazine"] for f in frames])}
    loaded = np.array([f["loaded"] for f in frames])
    step, turn = (0, "", 0), (0, "", 0)
    for k in joints:
        m = view @ joints[k]
        d = np.linalg.norm(np.diff(m[:, :3, 3], axis=0), axis=1) * 1000
        b = m[:, :3, :3] / np.linalg.norm(m[:, :3, :3], axis=1, keepdims=True)
        r = np.degrees(np.arccos(np.clip((np.einsum("nij,nij->n", b[1:], b[:-1]) - 1) / 2, -1, 1)))
        step, turn = max(step, (d.max(), k, int(d.argmax()) + 1)), max(turn, (r.max(), k, int(r.argmax()) + 1))
    print("== %s (%d frames): largest step %.0f mm %s at %d, turn %.0f deg %s at %d" % (label, n, *step, *turn))
    found = []
    for piece, m in joints.items():
        for part, p in at.items():
            local = np.linalg.inv(p) @ m
            q = np.einsum("nij,vj->nvi", local, hand[piece])[..., :3]
            deep = -gun[part](q).min(1) * 1000
            if part == "Magazine":
                deep[~loaded] = 0
            over = np.nonzero(deep > LIMIT)[0]
            if len(over):
                found.append((deep.max(), piece, part, over, int(deep.argmax())))
    for d, piece, part, over, worst in sorted(found, key=lambda e: -e[0]):
        spans = np.split(over, np.nonzero(np.diff(over) > 1)[0] + 1)
        print("   %-10s in %-8s up to %4.1f mm at %d; frames %s" % (piece, part, d, worst, " ".join("%d-%d" % (s[0], s[-1]) for s in spans)))
        bad += 1
print("%d pieces pass %.1f mm or more into the rifle" % (bad, LIMIT))
