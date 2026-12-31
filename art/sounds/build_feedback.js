// Rebuild from the CC0 source WAVs listed in docs/ASSETS.md.
const fs = require("node:fs");
const path = require("node:path");
const wav = require("../rifle/wav.js");

const [source = "../assets-dl/snd/reload"] = process.argv.slice(2);
const output = path.resolve(__dirname, "../../game/audio/feedback");
const rate = 32000;
const tau = 2 * Math.PI;
let seed = 3731689;

function noise() {
	seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
	return seed / 2147483648 - 1;
}

function bands() {
	let low = 0, mid = 0, high = 0;
	return () => {
		const raw = noise();
		low += 0.018 * (raw - low);
		mid += 0.095 * (raw - mid);
		high += 0.46 * (raw - high);
		return [low * 7, (mid - low) * 4, (high - mid) * 2.4];
	};
}

function modes(t, partials) {
	let sample = 0;
	for (const [hz, gain, decay, sweep = 0] of partials) {
		sample += gain * Math.sin(tau * (hz * t + sweep * t * t)) * Math.exp(-t / decay);
	}
	return sample;
}

function foley(file, offset, speed, gain, decay) {
	const clip = wav.read(path.join(source, file));
	return (t) => {
		const at = (offset + t * speed) * clip.rate;
		const index = Math.floor(at);
		return (clip.x[index] || 0) * gain * Math.exp(-t / decay);
	};
}

function render(name, seconds, sample, loop = false) {
	const length = Math.round(seconds * rate);
	const overlap = Math.round(rate * 0.12);
	const data = new Float32Array(length + (loop ? overlap : 0));
	const texture = bands();
	for (let i = 0; i < data.length; i++) data[i] = sample(i / rate, ...texture());
	const result = data.subarray(0, length);
	if (loop) {
		for (let i = 0; i < overlap; i++) {
			const blend = 0.5 - 0.5 * Math.cos(Math.PI * i / overlap);
			result[i] = data[length + i] * (1 - blend) + result[i] * blend;
		}
	} else {
		for (let i = 0; i < length; i++) {
			result[i] *= Math.min(1, i / 24) * Math.min(1, (length - 1 - i) / 240);
		}
	}
	let peak = 0, energy = 0, average = 0;
	for (const value of result) average += value / length;
	for (let i = 0; i < length; i++) {
		// The one-shot envelopes return to digital silence at their endpoint.
		result[i] -= loop ? average : average * Math.sin(Math.PI * i / (length - 1));
		peak = Math.max(peak, Math.abs(result[i]));
		energy += result[i] ** 2;
	}
	const desired = loop ? 0.19 : 0.155;
	const scale = Math.min(0.83 / peak, desired / Math.sqrt(energy / length));
	for (let i = 0; i < length; i++) result[i] *= scale;
	wav.write(path.join(output, name + ".wav"), result, rate);
	console.log(name, seconds.toFixed(3), "s", "peak", (20 * Math.log10(peak * scale)).toFixed(1),
		"dBFS, RMS", (20 * Math.log10(Math.sqrt(energy / length) * scale)).toFixed(1), "dBFS");
}

const latch = foley("gunreload1.wav", 0.082, 0.92, 0.36, 0.027);
const buckle = foley("clipload1.wav", 0.072, 0.83, 0.5, 0.050);
const bolt = foley("assaultriflereload1_0.wav", 0.092, 0.81, 0.38, 0.053);
// The hit and elimination sounds are built by build_hits.js. Their noise is still drawn here
// so every later sound stays sample for sample the same.
function skip(seconds) {
	const texture = bands();
	for (let i = Math.round(seconds * rate); i > 0; i--) texture();
}

for (let i = 0; i < 3; i++) {
	skip(0.063 + i * 0.005);
	render("step_" + i, 0.132 + i * 0.011, (t, low, mid, high) => {
		const toe = Math.max(0, t - (0.032 + i * 0.004));
		return modes(t, [[74 - 4 * i, 0.73, 0.024, -115], [157 + i * 12, 0.24, 0.024]]) +
			(low * 0.57 + mid * 0.43) * Math.exp(-t / 0.018) +
			(t > toe ? (mid * 0.39 + high * 0.19) * (1 - Math.exp(-toe / 0.004)) * Math.exp(-toe / 0.023) : 0) +
			buckle(t) * 0.48;
	});
}

skip(0.154);
render("hurt", 0.091, (t, low, mid, high) =>
	modes(t, [[89, 0.63, 0.028, -160], [190, 0.44, 0.020], [411, 0.19, 0.014]]) +
	(low * 0.6 + mid * 0.31 + high * 0.035) * Math.exp(-t / 0.019) + buckle(t) * 0.29);
render("jump", 0.119, (t, low, mid, high) =>
	modes(t, [[103, 0.48, 0.020, 190], [270, 0.28, 0.022, 530]]) +
	(low * 0.34 + mid * 0.47 + high * 0.22) * Math.exp(-t / 0.035) + latch(t));
render("land", 0.156, (t, low, mid, high) =>
	modes(t, [[67, 0.68, 0.039, -72], [121, 0.43, 0.030], [304, 0.21, 0.019]]) +
	(low * 0.59 + mid * 0.34 + high * 0.11) * Math.exp(-t / 0.034) + buckle(t) * 0.52);
render("catch", 0.124, (t, low, mid, high) =>
	modes(t, [[119, 0.44, 0.025], [385, 0.48, 0.022], [1120, 0.24, 0.019]]) +
	(mid * 0.58 + high * 0.50) * Math.exp(-t / 0.027) + bolt(t) * 0.68);
render("scrape", 0.151, (t, low, mid, high) => {
	const ratchet = 0.42 + 0.58 * Math.abs(Math.sin(tau * (23 * t + 41 * t * t)));
	return (low * 0.10 + mid * 0.64 + high * 0.38) * ratchet *
		(1 - Math.exp(-t / 0.008)) * Math.exp(-t / 0.046) +
		modes(t, [[460, 0.18, 0.046, -310], [961, 0.22, 0.025, 530]]) + latch(t) * 0.44;
});
render("dash", 0.176, (t, low, mid, high) =>
	(low * 0.39 + mid * 0.69 + high * 0.20) * (1 - Math.exp(-t / 0.006)) * Math.exp(-t / 0.052) +
	modes(t, [[96, 0.40, 0.034, -120], [360, 0.34, 0.046, -610]]) + bolt(t) * 0.47);
// ignite, leap, hover and boost are built by build_rigs.js. Their noise is still drawn here so every later
// sound stays sample for sample the same.
skip(0.142);
render("start", 0.205, (t, low, mid, high) =>
	modes(t, [[86, 0.49, 0.086, 184], [179, 0.22, 0.060, 520]]) +
	(low * 0.53 + mid * 0.49 + high * 0.13) * (1 - Math.exp(-t / 0.017)) *
	Math.exp(-t / 0.075) + latch(t) * 0.75);
skip(0.181 + 1.72 + 1.91);
