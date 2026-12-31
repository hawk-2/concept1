"""Builds the gun and hit sounds. Run from the repo root with Blender's python (needs numpy).
Synthesis, except the reload which layers the CC0 recordings in art/audio/src."""
import wave
import numpy as np

SR = 48000
GUN = "game/audio/gun/"
FB = "game/audio/feedback/"


def n(sec):
    return int(sec * SR)


def t(sec):
    return np.arange(n(sec)) / SR


def biquad(x, kind, f, q=0.707):
    w = 2 * np.pi * f / SR
    a, c = np.sin(w) / (2 * q), np.cos(w)
    if kind == "lp":
        b = ((1 - c) / 2, 1 - c, (1 - c) / 2)
    elif kind == "hp":
        b = ((1 + c) / 2, -(1 + c), (1 + c) / 2)
    else:  # band pass
        b = (a, 0.0, -a)
    b0, b1, b2 = (v / (1 + a) for v in b)
    a1, a2 = -2 * c / (1 + a), (1 - a) / (1 + a)
    y = np.zeros(len(x))
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x.tolist()):
        o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def noise(rng, sec, tau, kind=None, f=1000.0, q=0.707, attack=0.0003):
    x = rng.standard_normal(n(sec))
    if kind:
        x = biquad(x, kind, f, q)
    x /= np.abs(x).max()
    k = t(sec)
    return x * np.exp(-k / tau) * np.minimum(1, k / attack)


def sweep(sec, f0, f1, ftau, tau, attack=0.001):
    k = t(sec)
    f = f1 + (f0 - f1) * np.exp(-k / ftau)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-k / tau) * np.minimum(1, k / attack)


def ring(rng, sec, modes, tau):
    k = t(sec)
    y = sum(a * np.sin(2 * np.pi * f * rng.uniform(.98, 1.02) * k) * np.exp(-k / (tau * d)) for f, a, d in modes)
    return y * np.minimum(1, k / 0.0004)


def add(dst, src, at=0.0, gain=1.0):
    i = n(at)
    m = min(len(src), len(dst) - i)
    dst[i:i + m] += src[:m] * gain


def sat(x, drive):
    return np.tanh(x * drive) / np.tanh(drive)


def save(path, x, peak_db, fade=0.02):
    x = biquad(x, "hp", 32)
    k = n(fade)
    x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    x[:8] *= np.linspace(0, 1, 8)
    x *= 10 ** (peak_db / 20) / np.abs(x).max()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(np.round(x * 32767).astype("<i2").tobytes())


BOLT = [(1850, 1, 1), (2730, .7, .8), (4100, .5, .5), (760, .5, 1.3)]


def shot(seed):
    rng = np.random.default_rng(seed)
    d = 0.46
    j = rng.uniform(.93, 1.07)
    body = np.zeros(n(d))
    add(body, sweep(d, 175 * j, 52 * j, .026, .085), gain=1.0)
    add(body, sweep(d, 420 * j, 170 * j, .012, .045), gain=.45)  # small speakers
    add(body, noise(rng, d, .032, "lp", 420), gain=.5)
    x = sat(body, 2.4) * .5
    add(x, noise(rng, .08, .009, "hp", 2200), gain=1.1)  # crack
    add(x, noise(rng, .15, .032, "bp", 1100 * j, .6), gain=.75)
    add(x, ring(rng, .08, BOLT, .012), .034 + rng.uniform(0, .004), .11)
    add(x, noise(rng, .03, .004, "hp", 3000), .034, .12)
    add(x, ring(rng, .08, BOLT, .009), .066 + rng.uniform(0, .005), .08)
    tail = noise(rng, d - .05, .11, "lp", 1500, attack=.02)
    add(x, tail, .05, .16)
    add(x, noise(rng, .2, .05, "bp", 700, .7, .004), .11 + rng.uniform(0, .015), .1)
    return sat(x, 1.2)


def remote(seed):
    rng = np.random.default_rng(seed)
    d = 0.7
    j = rng.uniform(.93, 1.07)
    body = np.zeros(n(d))
    add(body, sweep(d, 140 * j, 46 * j, .035, .13, .002))
    add(body, sweep(d, 310 * j, 150 * j, .02, .07, .002), gain=.45)
    add(body, noise(rng, d, .07, "lp", 500, attack=.002), gain=.6)
    x = sat(body, 2.0) * .65
    add(x, noise(rng, .2, .022, "bp", 900, .6, .001), gain=.65)
    add(x, noise(rng, .1, .006, "bp", 2400, .8), gain=.22)
    for at, g in ((.13, .22), (.24, .13), (.37, .07)):
        add(x, noise(rng, .3, .07, "lp", 900, attack=.006), at + rng.uniform(-.01, .01), g)
    return biquad(x, "lp", 3800)


def tail():
    rng = np.random.default_rng(40)
    d = 1.1
    x = noise(rng, d, .28, "lp", 900, attack=.03) * .7
    add(x, noise(rng, d, .2, "bp", 220, .8, .02), gain=.6)
    for at, g in ((.09, .5), (.21, .35), (.38, .22)):
        add(x, noise(rng, .3, .05, "lp", 1800, attack=.004), at, g)
    return x


def impact(seed):
    rng = np.random.default_rng(seed)
    x = np.zeros(n(.26))
    add(x, sweep(.26, 260 + seed * 9, 75, .014, .04))
    x = sat(x, 2.0) * .8
    add(x, noise(rng, .1, .006, "hp", 1800), gain=.8)
    add(x, noise(rng, .2, .035, "bp", 750 + seed * 60, .8), gain=.7)
    for _ in range(7):  # grit
        add(x, noise(rng, .012, .002, "bp", rng.uniform(1500, 5000), 2), rng.uniform(.02, .17), rng.uniform(.08, .25))
    return x


def body_hit(seed):
    rng = np.random.default_rng(seed)
    d = .095
    x = np.zeros(n(d))
    add(x, sweep(d, 330, 95, .012, .028))
    x = sat(x, 2.2) * .9
    add(x, noise(rng, d, .006, "bp", 2600, .7), gain=.75)
    add(x, ring(rng, d, [(1250, 1, 1), (2150, .6, .7), (3400, .35, .5)], .016), gain=.35)
    return x


def kill():
    rng = np.random.default_rng(91)
    d = .65
    x = np.zeros(n(d))
    add(x, sweep(d, 150, 42, .06, .17))
    add(x, sweep(d, 300, 140, .03, .08), gain=.4)
    x = sat(x, 2.4)
    add(x, noise(rng, .15, .02, "bp", 1500, .6), gain=.65)
    add(x, ring(rng, d, [(392, 1, 1), (587, .8, .9), (1180, .45, .7), (1760, .3, .5)], .13), .02, .28)
    add(x, noise(rng, .4, .1, "lp", 700, attack=.01), .09, .25)
    return x


def recording(name):
    with wave.open("art/audio/src/" + name + ".wav") as w:
        assert w.getframerate() == SR and w.getsampwidth() == 2
        a = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float)
        a = a.reshape(-1, w.getnchannels()).mean(1)
    return a / np.abs(a).max()


def reload(name, seed, clunk_at, weight):
    rng = np.random.default_rng(seed)
    src = recording(name)
    x = np.zeros(max(len(src), n(clunk_at + .2)))
    add(x, src, gain=.75)
    thunk = sat(sweep(.18, 280, 80, .015, .04), 2.0)
    add(thunk, noise(rng, .08, .012, "bp", 900, .8), gain=.5)
    add(thunk, ring(rng, .1, [(640, 1, 1), (1520, .5, .6)], .02), gain=.25)
    add(x, thunk, clunk_at, weight)
    return x, clunk_at


for i in range(4):
    save(GUN + "shot_%d.wav" % (i + 1), shot(11 + i), -1.0, .08)
for i in range(3):
    save(GUN + "remote_%d.wav" % (i + 1), remote(21 + i), -1.5, .1)
    save(GUN + "impact_%d.wav" % (i + 1), impact(i + 1), -2.0)
save(GUN + "shot_tail.wav", tail(), -4.0, .25)
for name, seed, peak, weight in (("reload_out", 51, -3.0, .5), ("reload_in", 52, -1.5, .9), ("reload_bolt", 53, -1.5, .7)):
    src = recording(name)
    # Put the low clunk on the loudest moment of the recording.
    at = max(0, np.argmax(np.abs(src) > .5) / SR - .001)
    save(GUN + name + ".wav", reload(name, seed, at, weight)[0], peak)
for i in range(4):
    save(FB + "hit_%d.wav" % i, body_hit(60 + i), -1.2, .012)
# headshot.wav is built by art/sounds/build_rigs.js.
save(FB + "eliminated.wav", kill(), -1.0, .08)
