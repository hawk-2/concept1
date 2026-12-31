// Cuts the gun sounds from the CC0 recordings listed in docs/ASSETS.md.
// node build_sounds.js <folder with downloads> <output folder> <wav helper>
const [,, SRC, OUT, HELPER] = process.argv;
const wav = require(require("path").resolve(HELPER));
const RATE = 48000, LIB = SRC + "/lib/Prepared SFX Library/";
const load = p => { const w = wav.read(p); let x = w.x;
  if (w.rate === 96000) { const h = new Float32Array(x.length >> 1); for (let i = 1; i < h.length - 1; i++) h[i] = .25 * x[2*i-1] + .5 * x[2*i] + .25 * x[2*i+1]; x = h; }
  else if (w.rate !== RATE) { const k = w.rate / RATE, h = new Float32Array(Math.floor(x.length / k) - 1); for (let i = 0; i < h.length; i++) { const t = i * k, j = t | 0; h[i] = x[j] + (x[j+1] - x[j]) * (t - j); } x = h; }
  return x; };
// Start right at the attack near the given time.
const cut = (x, at, sec) => { let i = Math.max(0, Math.round((at - .06) * RATE)), pk = 0; const end = i + .16 * RATE;
  for (let j = i; j < end; j++) pk = Math.max(pk, Math.abs(x[j] || 0)); while (i < end && Math.abs(x[i]) < pk * .12) i++;
  return x.slice(Math.max(0, i - 40), i + Math.round(sec * RATE)); };
const normal = (x, peak) => { let m = 0; for (const v of x) m = Math.max(m, Math.abs(v)); return x.map(v => v / m * peak); };
const fade = (x, hold, tau) => x.map((v, i) => { const t = i / RATE, left = (x.length - i) / (.02 * RATE); return v * Math.min(1, i / 24) * (t < hold ? 1 : Math.exp(-(t - hold) / tau)) * Math.min(1, left); });
const thump = x => x.map((v, i) => { const t = i / RATE; return Math.tanh((v * 1.5 + .55 * Math.sin(2 * Math.PI * (52 * t + 3.4 * (1 - Math.exp(-t * 26)))) * Math.exp(-t * 24)) * 1.15); });
const ak = load(LIB + "AK-47/C_28P.wav");
[.60, 3.24, 6.02, 9.14].forEach((t, i) => wav.write(`${OUT}/shot_${i + 1}.wav`, normal(fade(thump(normal(cut(ak, t, .62), 1)), .07, .11), .89), RATE));
wav.write(`${OUT}/shot_tail.wav`, normal(cut(ak, 9.14, 1.7).map((v, i) => { const t = i / RATE; return v * (1 - Math.exp(-t / .09)) * Math.exp(-t / .55); }), .6), RATE);
const clip = (file, at, sec, out, peak) => wav.write(`${OUT}/${out}.wav`, normal(fade(cut(load(`${SRC}/reload/${file}.wav`), at, sec), sec * .5, sec * .2), peak), RATE);
clip("gunreload1", .18, .34, "reload_out", .7);
clip("clipload1", .08, .19, "reload_in", .8);
clip("assaultriflereload1_0", 1.04, .46, "reload_bolt", .8);
// Chipped concrete: a short dull knock with grit.
let seed = 7; const noise = () => (seed = (seed * 16807) % 2147483647) / 1073741823.5 - 1;
for (let k = 1; k <= 3; k++) { let low = 0, mid = 0; const x = new Float32Array(RATE * .16);
  for (let i = 0; i < x.length; i++) { const t = i / RATE, n = noise(); low += (n - low) * (.05 + .012 * k); mid += (n - mid) * .35; x[i] = low * 2.6 * Math.exp(-t * 55) + (n - mid) * .35 * Math.exp(-t * 90) + mid * .22 * Math.exp(-t * 26) * (Math.abs(noise()) > .6 ? 1 : .25); }
  wav.write(`${OUT}/impact_${k}.wav`, normal(fade(x, .1, .03), .7), RATE); }
