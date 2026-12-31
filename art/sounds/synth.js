// Filters, oscillators and the WAV writer shared by build_rigs.js and build_weapons.js.
const fs = require("node:fs");
const path = require("node:path");

const output = path.resolve(__dirname, "../../game/audio");
const rate = 48000;
const tau = 2 * Math.PI;

function random(seed) {
	let state = seed >>> 0;
	return () => {
		state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
		return state / 2147483648 - 1;
	};
}

// 1 - exp(-tau * hz / rate): the coefficient of a one-pole filter at this cut-off.
function pole(hz) {
	return 1 - Math.exp(-tau * hz / rate);
}

// One-pole low-pass. The cut-off may be moved per sample.
function low(hz) {
	let y = 0;
	return (x, k = pole(hz)) => (y += k * (x - y));
}

function high(hz) {
	let y = 0;
	const k = pole(hz);
	return (x) => (y += k * (x - y), x - y);
}

// Band-pass with its peak at hz.
function band(hz, q = 1) {
	const w = tau * hz / rate, alpha = Math.sin(w) / (2 * q), c = Math.cos(w);
	const b0 = alpha / (1 + alpha), a1 = -2 * c / (1 + alpha), a2 = (1 - alpha) / (1 + alpha);
	let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
	return (x) => {
		const y = b0 * (x - x2) - a1 * y1 - a2 * y2;
		x2 = x1; x1 = x; y2 = y1; y1 = y;
		return y;
	};
}

// Two-pole resonator whose cut-off may sweep per sample. Band output with peak gain q.
function sweep() {
	let low = 0, mid = 0;
	return (x, hz, q = 1) => {
		const f = 2 * Math.sin(Math.PI * Math.min(hz, rate / 6) / rate);
		mid += f * (x - low - mid / q);
		low += f * mid;
		return mid;
	};
}

// Damped partials [hz, gain, decay, sweep, at]: hz drifts by 2 * sweep a second, from at seconds on.
function modes(t, partials) {
	let sample = 0;
	for (const [hz, gain, decay, drift = 0, at = 0] of partials) {
		const u = t - at;
		if (u >= 0) sample += gain * Math.sin(tau * (hz * u + drift * u * u)) * Math.exp(-u / decay);
	}
	return sample;
}

// Noise with a corner near `hz`, the same for the same t: smooth between random points 1 / (2 * hz) apart.
function rough(t, hz, salt) {
	const at = t * 2 * hz, index = Math.floor(at), mix = at - index, ease = mix * mix * (3 - 2 * mix);
	const point = i => ((Math.imul(i + salt * 7919, 2654435761) ^ Math.imul(i, 40503)) >>> 0) / 2147483648 - 1;
	return point(index) * (1 - ease) + point(index + 1) * ease;
}

// The weight under an impact: a burst of low noise from hz0 down to hz1's octave. No tone falls in it.
function thump(t, hz0, hz1, decay, drive = 2.5) {
	if (t < 0) return 0;
	const body = 1.1 * rough(t, hz0, 1) * Math.exp(-t / (decay * 0.5)) + 1.3 * rough(t, hz1 * 1.6, 2);
	return Math.tanh(drive * body) / Math.tanh(drive) * Math.min(1, t / 0.001) * Math.exp(-t / decay);
}

// A partial whose pitch falls from hz0 to hz1.
function chirp(t, hz0, hz1, settle, decay, gain) {
	if (t < 0) return 0;
	const phase = hz1 * t + (hz0 - hz1) * settle * (1 - Math.exp(-t / settle));
	return gain * Math.sin(tau * phase) * Math.exp(-t / decay);
}

const SAW = [1, 0.5, 0.3, 0.18];
// A geared motor at about the mean of hz0 and hz1: rough noise chopped by its teeth. It holds its pitch.
function motor(t, run, hz0, hz1) {
	if (t < 0) return 0;
	const hz = (hz0 + hz1) / 2, tooth = Math.exp(-((t * hz) % 1) * 3);
	return 2.2 * tooth * (0.7 * rough(t, hz * 6, 3) + 0.5 * rough(t, hz * 2.3, 4));
}

// Bursts that each begin at one of the given times.
function grains(t, times, decay = 0.006) {
	let sum = 0;
	for (const at of times) if (t >= at) sum += Math.exp(-(t - at) / decay);
	return sum;
}

// White noise that repeats exactly over its length: the two ends are blended into each other.
function cyclic_noise(length, next) {
	const x = new Float64Array(length), blend = Math.round(rate * 0.25);
	for (let i = 0; i < length; i++) x[i] = next();
	for (let i = 0; i < blend; i++) {
		const w = 0.5 - 0.5 * Math.cos(Math.PI * i / blend);
		x[i] = x[i] * w + x[length - blend + i] * (1 - w);
	}
	return x;
}

// Filters a cyclic signal round twice, so the filter's memory wraps with it; unit RMS, even peaks.
function cyclic(x, filter, drive = 1.5) {
	const length = x.length, y = new Float64Array(length);
	for (let pass = 0; pass < 2; pass++)
		for (let i = 0; i < length; i++) {
			const value = filter(x[i]);
			if (pass) y[i] = Math.tanh(drive * value) / drive;
		}
	let energy = 0;
	for (let i = 0; i < length; i++) energy += y[i] * y[i];
	const scale = 1 / Math.sqrt(energy / length);
	for (let i = 0; i < length; i++) y[i] *= scale;
	return y;
}

const db = value => (20 * Math.log10(value + 1e-12)).toFixed(1);

function write(file, data) {
	const buffer = Buffer.alloc(44 + data.length * 2);
	buffer.write("RIFF", 0); buffer.writeUInt32LE(36 + data.length * 2, 4); buffer.write("WAVE", 8);
	buffer.write("fmt ", 12); buffer.writeUInt32LE(16, 16); buffer.writeUInt16LE(1, 20); buffer.writeUInt16LE(1, 22);
	buffer.writeUInt32LE(rate, 24); buffer.writeUInt32LE(rate * 2, 28); buffer.writeUInt16LE(2, 32); buffer.writeUInt16LE(16, 34);
	buffer.write("data", 36); buffer.writeUInt32LE(data.length * 2, 40);
	data.forEach((value, index) => buffer.writeInt16LE(Math.round(value * 32767), 44 + index * 2));
	fs.mkdirSync(path.dirname(path.join(output, file)), { recursive: true });
	fs.writeFileSync(path.join(output, file + ".wav"), buffer);
}

// The cues build_military.js owns: the older scripts still draw them, and are not written.
const MILITARY = [/^gun\/shot_(\d|brick|concrete|steel)$/, /^gun\/remote_(\d|brick|concrete|steel)$/, /^gun\/shot_tail$/, /^gun\/sniper_(\d|brick|concrete|steel)$/, /^gun\/sniper_remote_(\d|brick|concrete|steel)$/, /^gun\/pistol_(\d|brick|concrete|steel)$/, /^gun\/pistol_remote_(\d|brick|concrete|steel)$/, /^gun\/impact_(\d|brick|concrete|steel)$/, /^gun\/casing_(\d|brick|concrete|steel)$/, /^gun\/knife_(\d|brick|concrete|steel)$/, /^gun\/knife_armour_(\d|brick|concrete|steel)$/, /^gun\/knife_wall_(\d|brick|concrete|steel)$/, /^gun\/knife_heavy_armour_(\d|brick|concrete|steel)$/, /^gun\/knife_heavy_wall_(\d|brick|concrete|steel)$/, /^feedback\/hit_(\d|brick|concrete|steel)$/, /^feedback\/headshot$/, /^feedback\/eliminated$/, /^feedback\/knife_heavy_kill$/, /^feedback\/hurt$/, /^feedback\/death$/, /^feedback\/step_(\d|brick|concrete|steel)$/, /^feedback\/jump$/, /^feedback\/land$/, /^jetpack\/thud$/, /^feedback\/catch$/, /^feedback\/scrape$/, /^feedback\/dash$/, /^feedback\/leap$/, /^climber\/claw_(\d|brick|concrete|steel)_(\d|brick|concrete|steel)$/, /^climber\/servo_(\d|brick|concrete|steel)$/, /^climber\/reach$/, /^climber\/snap_back$/, /^climber\/transfer_hit$/, /^climber\/release$/, /^climber\/settle$/, /^climber\/corner$/, /^climber\/mantle$/, /^jetpack\/sputter$/, /^jetpack\/cough$/, /^jetpack\/recharge$/, /^jetpack\/shift$/, /^claw\/fire$/, /^claw\/latch$/, /^claw\/break$/, /^claw\/miss$/, /^claw\/cable_loop$/, /^claw\/reel_loop$/];

// `make` draws its own noise and returns the sample at t seconds (and, for loops, the sample index).
function render(name, seconds, make, { loop = false, peak = -1.5, rms = 0, fade = 0.006, seed = 1, military = false } = {}) {
	if (!military && MILITARY.some(pattern => pattern.test(name))) return;
	const length = Math.round(seconds * rate);
	const data = new Float64Array(length);
	const sample = make(random(seed));
	for (let i = 0; i < length; i++) data[i] = sample(i / rate, i);
	let mean = 0;
	for (const value of data) mean += value / length;
	for (let i = 0; i < length; i++) data[i] -= mean;
	if (!loop) {
		// Nothing below the hearing range, and both ends return to silence.
		const blocker = low(16), out = Math.round(fade * rate);
		for (let i = 0; i < length; i++) {
			data[i] -= blocker(data[i]);
			data[i] *= Math.min(1, i / 8) * (i < length - out ? 1 : Math.cos(Math.PI / 2 * (i - (length - out)) / out) ** 2);
		}
	}
	let top = 0, energy = 0;
	for (let i = 0; i < length; i++) {
		top = Math.max(top, Math.abs(data[i]));
		energy += data[i] * data[i];
	}
	const scale = Math.min(10 ** (peak / 20) / top, rms ? rms / Math.sqrt(energy / length) : Infinity);
	const highs = high(8000);
	let above = 0, seam = 0, step = 0;
	for (let i = 0; i < length; i++) {
		data[i] *= scale;
		const hiss = highs(data[i]);
		above += hiss * hiss;
		if (i) step += Math.abs(data[i] - data[i - 1]);
	}
	seam = Math.abs(data[length - 1] - data[0]) / (step / (length - 1));
	write(name, data);
	console.log(name.padEnd(28), (seconds * 1000).toFixed(0).padStart(4), "ms peak", db(top * scale).padStart(5), "dBFS  rms",
		db(Math.sqrt(energy / length) * scale).padStart(5), "dBFS  above 8k", db(Math.sqrt(above / energy)).padStart(6), "dB",
		loop ? " seam " + seam.toFixed(2) : "");
}

module.exports = { rate, tau, random, pole, low, high, band, sweep, modes, thump, chirp, motor, grains, cyclic_noise, cyclic, render };
