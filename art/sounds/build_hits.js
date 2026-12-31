// Hit and elimination confirmations: struck armour plate, synthesized with CC0 metal clacks layered in.
// node art/sounds/build_hits.js [folder containing source WAVs]
const path = require("node:path");
const wav = require("../rifle/wav.js");

const [source = "../assets-dl/snd/reload"] = process.argv.slice(2);
const output = path.resolve(__dirname, "../../game/audio/feedback");
const rate = 48000;
const tau = 2 * Math.PI;
const PEAK = 0.89; // -1 dBFS

let seed = 90210;
function noise() {
	seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
	return seed / 2147483648 - 1;
}

// A struck plate: damped partials that are not harmonics of each other.
function modes(t, partials) {
	let sample = 0;
	for (const [hz, gain, decay, sweep = 0] of partials) {
		sample += gain * Math.sin(tau * (hz * t + sweep * t * t)) * Math.exp(-t / decay);
	}
	return sample;
}

function foley(file, offset, speed) {
	const clip = wav.read(path.join(source, file));
	return (t) => {
		if (t < 0) return 0;
		const at = (offset + t * speed) * clip.rate;
		const index = Math.floor(at);
		const frac = at - index;
		return (clip.x[index] || 0) * (1 - frac) + (clip.x[index + 1] || 0) * frac;
	};
}

// Noise above about `hz`, and a band around it.
function filters() {
	let a = 0, b = 0, c = 0;
	return (hz) => {
		const raw = noise();
		const k = 1 - Math.exp(-tau * hz / rate);
		a += k * (raw - a);
		b += Math.min(1, k * 2.2) * (raw - b);
		c += k * 0.35 * (raw - c);
		return { high: raw - a, band: b - c };
	};
}

function render(name, seconds, drive, sample) {
	const length = Math.round(seconds * rate);
	const data = new Float32Array(length);
	const filter = filters();
	for (let i = 0; i < length; i++) data[i] = sample(i / rate, filter);
	let peak = 0;
	for (const value of data) peak = Math.max(peak, Math.abs(value));
	// Soft saturation keeps the tick dense enough to sit beside the rifle.
	for (let i = 0; i < length; i++) data[i] = Math.tanh(drive * data[i] / peak);
	peak = 0;
	for (const value of data) peak = Math.max(peak, Math.abs(value));
	const fadeIn = 12, fadeOut = Math.round(rate * 0.012);
	let energy = 0;
	for (let i = 0; i < length; i++) {
		data[i] *= PEAK / peak * Math.min(1, i / fadeIn) * Math.min(1, (length - 1 - i) / fadeOut);
		energy += data[i] ** 2;
	}
	wav.write(path.join(output, name + ".wav"), data, rate);
	console.log(name, (seconds * 1000).toFixed(0), "ms, peak", (20 * Math.log10(PEAK)).toFixed(1),
		"dBFS, RMS", (10 * Math.log10(energy / length)).toFixed(1), "dBFS");
}

const latch = foley("gunreload1.wav", 0.082, 1.25);
const buckle = foley("clipload1.wav", 0.072, 1.1);
const bolt = foley("assaultriflereload1_0.wav", 0.092, 0.78);

// Four strikes on slightly different spots of the plate.
const VARIANTS = [[1.0, 1.0], [1.055, 0.96], [0.945, 1.05], [1.025, 1.02]];
VARIANTS.forEach(([tune, ring], i) => {
	render("hit_" + i, 0.078 + i * 0.002, 1.7, (t, filter) => {
		const n = filter(3200);
		return n.high * 1.1 * Math.exp(-t / 0.0016) + // dry transient
			modes(t, [[2430 * tune, 0.62, 0.014 * ring], [3760 * tune, 0.46, 0.010 * ring],
				[5320 * tune, 0.24, 0.007], [1610 * tune, 0.34, 0.017 * ring]]) + // bright tick
			modes(t, [[215 * tune, 0.55, 0.018, -1400], [680 * tune, 0.22, 0.012]]) + // low body
			latch(t) * 0.55 * Math.exp(-t / 0.02);
	});
});

// The plate gives way: a thud, three cracking bursts and loose pieces settling.
const GRAINS = [[0, 1.0, 0.010], [0.021, 0.75, 0.009], [0.047, 0.62, 0.014]];
const DEBRIS = [[0.098, 3150, 0.30], [0.131, 2260, 0.24], [0.168, 3900, 0.17], [0.212, 2700, 0.12],
	[0.249, 4400, 0.07]];
render("eliminated", 0.34, 1.9, (t, filter) => {
	const n = filter(1100);
	let crunch = 0;
	for (const [at, gain, decay] of GRAINS) {
		if (t >= at) crunch += gain * Math.exp(-(t - at) / decay);
	}
	let pieces = 0;
	for (const [at, hz, gain] of DEBRIS) {
		if (t >= at) pieces += modes(t - at, [[hz, gain, 0.011], [hz * 1.47, gain * 0.5, 0.007]]);
	}
	return (n.band * 1.5 + n.high * 0.55) * crunch +
		modes(t, [[118, 1.0, 0.075, -130], [236, 0.45, 0.045, -240]]) + // weight
		modes(t, [[433, 0.42, 0.070, -90], [1137, 0.40, 0.055], [1873, 0.26, 0.042],
			[2931, 0.18, 0.030]]) + // breaking metal
		buckle(t) * 0.8 * Math.exp(-t / 0.05) + bolt(t - 0.035) * 0.9 + pieces;
});
