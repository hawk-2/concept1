// The two environments, hanging under a deck, and the powered knife. Synthesis only, no recordings.
// node art/sounds/build_places.js
const { rate, tau, low, high, band, modes, thump, cyclic_noise, cyclic, render } = require("./synth.js");

const env = (t, decay, attack = 0.0005, at = 0) => t < at ? 0 : (1 - Math.exp(-(t - at) / attack)) * Math.exp(-(t - at) / decay);

// ─── Ambience beds: 8 s loops, so every tone and swell is a multiple of 1/8 Hz ─
const BED = 8;

// Concrete: wind gusting between slabs, a thin whistle at their edges and a far industrial drone.
render("environment/concrete_bed", BED, (next) => {
	const white = cyclic_noise(BED * rate, next);
	const wind = cyclic(white, band(380, 0.7)), body = cyclic(white, low(120)), whistle = cyclic(white, band(940, 9));
	const lfo = (t, hz, at) => 0.5 + 0.5 * Math.sin(tau * hz * t + at);
	return (t, i) => wind[i] * (0.2 + 0.22 * lfo(t, 0.25, 0) * lfo(t, 0.125, 1))
		+ whistle[i] * 0.07 * lfo(t, 0.125, 4) ** 3 + body[i] * 0.16
		+ (0.11 * Math.sin(tau * 46 * t) + 0.09 * Math.sin(tau * 46.5 * t) + 0.04 * Math.sin(tau * 69.25 * t)
			+ 0.02 * Math.sin(tau * 92.5 * t)) * (0.8 + 0.2 * lfo(t, 0.375, 2));
}, { loop: true, peak: -3, seed: 300 });

// Grid: a mains hum from the lit edges and faint data ticks, with hardly any air.
render("environment/grid_bed", BED, (next) => {
	const white = cyclic_noise(BED * rate, next);
	const air = cyclic(white, high(5200)), floor = cyclic(white, low(200));
	// [seconds, Hz, gain]: ticks in short uneven runs.
	const ticks = [[0.61, 4200, 1], [0.66, 5600, 0.6], [0.74, 4200, 0.5], [2.37, 3100, 0.8], [3.92, 6300, 0.6],
		[3.95, 6300, 0.6], [4.01, 4700, 0.8], [5.48, 3600, 0.5], [6.83, 5200, 0.9], [6.91, 3900, 0.5]];
	return (t, i) => {
		let data = 0;
		for (const [at, hz, gain] of ticks) if (t >= at && t < at + 0.03) data += gain * Math.sin(tau * hz * (t - at)) * Math.exp(-(t - at) / 0.0035);
		return 0.2 * Math.sin(tau * 60 * t) + 0.17 * Math.sin(tau * 120 * t + 0.6) + 0.07 * Math.sin(tau * 180 * t)
			+ 0.025 * Math.sin(tau * 420 * t) * (0.6 + 0.4 * Math.sin(tau * 0.5 * t))
			+ 0.008 * Math.sin(tau * 2880 * t) + air[i] * 0.006 + floor[i] * 0.04 + data * 0.2;
	};
}, { loop: true, peak: -8, seed: 301 });

// ─── Reflections: what a shot or a claw gets back ────────────────────────────
// [seconds, gain] of each return. Concrete's are wide apart, hard and dry; the grid's come at once and ring cold.
function returns(name, seconds, seed, hits, { hz, q, decay, ring = [], wash = 0, peak }) {
	render("environment/" + name, seconds, (next) => {
		const face = band(hz, q), edge = high(2500), diffuse = low(1800);
		return (t) => {
			const white = next(), slap = face(white) * 1.6 + edge(white) * 0.4;
			let sample = diffuse(white) * env(t, seconds / 4, 0.02, hits[0][0]) * wash;
			for (const [at, gain] of hits) {
				if (t < at) continue;
				sample += gain * (slap * Math.exp(-(t - at) / decay) + modes(t - at, ring));
			}
			return sample;
		};
	}, { seed, peak, fade: 0.03 });
}
const WALL = { hz: 1500, q: 0.6, decay: 0.008 };
const PANE = { hz: 3400, q: 1.6, decay: 0.004, ring: [[2870, 0.16, 0.022], [4410, 0.1, 0.016]] };
returns("concrete_tail", 0.75, 310, [[0.012, 1], [0.085, 0.7], [0.19, 0.45], [0.34, 0.25], [0.52, 0.12]],
	{ ...WALL, wash: 0.12, peak: -4 });
returns("concrete_slap", 0.3, 311, [[0.042, 1], [0.096, 0.5], [0.17, 0.22]], { ...WALL, peak: -4 });
returns("grid_tail", 0.3, 312, [[0.004, 1], [0.017, 0.75], [0.031, 0.55], [0.052, 0.35], [0.083, 0.2], [0.125, 0.1]],
	{ ...PANE, peak: -5 });
returns("grid_slap", 0.14, 313, [[0.011, 1], [0.023, 0.6], [0.038, 0.3]], { ...PANE, peak: -5 });

// ─── Hanging under a deck ────────────────────────────────────────────────────

// A creak of loaded metal: stick and slip, the slips coming further apart as the frame takes up.
function creak(t, at, seconds, hz, step) {
	const u = t - at;
	if (u < 0 || u > seconds) return 0;
	const slips = u * step * (1 - 0.35 * u / seconds);
	const since = (slips % 1) / step;
	return Math.sin(tau * hz * since) * Math.exp(-since / 0.0035) * Math.sin(Math.PI * u / seconds)
		+ 0.5 * Math.sin(tau * hz * 2.31 * since) * Math.exp(-since / 0.002) * Math.sin(Math.PI * u / seconds);
}

// The weight comes onto the claws: they bite, the body sags into them a moment later, the frame creaks.
[0, 1, 2].forEach((variant) => {
	const spot = [1, 0.93, 1.07][variant];
	render(`climber/hang_load_${variant}`, 0.45, (next) => {
		const grit = band(1500 * spot, 1.2);
		return (t) => {
			const white = next();
			return grit(white) * env(t, 0.012) * 0.6 + modes(t, [[640 * spot, 0.3, 0.03], [1370 * spot, 0.2, 0.02]])
				+ thump(t - 0.04, 105 * spot, 40, 0.085, 2.8) * 0.9 + creak(t, 0.07, 0.3, 520 * spot, 62) * 0.55;
		};
	}, { seed: 320 + variant, peak: -3, fade: 0.03 });
});

// Hanging still: one slow creak.
render("climber/hang_creak", 0.55, () => (t) => creak(t, 0, 0.5, 410, 34) + creak(t, 0.12, 0.3, 730, 47) * 0.4,
	{ seed: 323, peak: -6, fade: 0.03 });

// Letting go of a deck: the load comes off, both claws unlatch heavily and the frame springs back.
render("climber/hang_drop", 0.5, (next) => {
	const scrape = band(1300, 0.8), air = low(900);
	return (t) => {
		const white = next();
		return creak(t, 0, 0.07, 600, 110) * 0.5 + thump(t - 0.05, 130, 36, 0.11, 3) * 1.1
			+ modes(t - 0.05, [[310, 0.5, 0.06], [720, 0.4, 0.04], [1580, 0.25, 0.025]]) + modes(t - 0.075, [[1180, 0.25, 0.02]])
			+ scrape(white) * env(t, 0.035, 0.004, 0.05) * 0.8 + air(white) * env(t, 0.1, 0.05, 0.1) * 0.5;
	};
}, { seed: 324, peak: -2.5, fade: 0.04 });

// ─── The powered knife ───────────────────────────────────────────────────────

// Idle: the lit core, a low pair beating and a thin upper partial. Repeats every two seconds.
render("gun/knife_idle", 2, () => (t) => Math.sin(tau * 180 * t) + 0.8 * Math.sin(tau * 181.5 * t)
	+ 0.3 * Math.sin(tau * 360 * t) + (0.1 + 0.05 * Math.sin(tau * 3 * t)) * Math.sin(tau * 1440 * t),
	{ loop: true, peak: -6, seed: 330 });

// A charge rising until the blade lands, `seconds` long: a whine climbing from hz0 to hz1 and a crackle thickening.
function charge(name, seconds, seed, hz0, hz1, peak) {
	render("gun/" + name, seconds + 0.03, (next) => {
		const spark = high(3000);
		return (t) => {
			const white = next(), u = Math.min(t / seconds, 1);
			const phase = tau * (hz0 * t + (hz1 - hz0) * seconds * u ** 3 / 3 + (hz1 - hz0) * Math.max(t - seconds, 0));
			const swell = u * u * (t < seconds ? 1 : Math.max(0, 1 - (t - seconds) / 0.03));
			const crackle = Math.abs(Math.sin(tau * (30 * t + 120 * t * t / seconds))) ** 12;
			return swell * (Math.sin(phase) + 0.45 * Math.sin(2.01 * phase) + 0.2 * Math.sin(3.03 * phase) + spark(white) * crackle * 1.4);
		};
	}, { seed, peak, fade: 0.012 });
}
charge("knife_charge_1", 0.12, 331, 500, 2300, -5);
charge("knife_charge_2", 0.12, 332, 540, 2500, -5);
charge("knife_heavy_charge", 0.3, 333, 170, 1900, -4);

// The charge leaves into what was struck: a hard crack, arcing that stutters out, and on the stab a boom under it.
function discharge(name, seconds, seed, spot, weight) {
	render("gun/" + name, seconds, (next) => {
		const snap = high(1800), arc = band(2600 * spot, 0.8);
		return (t) => {
			const white = next(), stutter = Math.sin(tau * 97 * spot * t + 3 * Math.sin(tau * 31 * t)) > 0.2 ? 1 : 0.1;
			return snap(white) * env(t, 0.006, 0.0002) * 1.4
				+ (arc(white) * 1.8 + 0.3 * Math.sign(Math.sin(tau * 118 * spot * t))) * stutter * env(t, seconds / 5, 0.002)
				+ thump(t, 190 * spot, 48, 0.03 + 0.06 * weight, 3) * weight;
		};
	}, { seed, peak: -2.5, fade: 0.03 });
}
discharge("knife_discharge_1", 0.26, 340, 1, 0.5);
discharge("knife_discharge_2", 0.26, 341, 1.09, 0.5);
discharge("knife_heavy_discharge_1", 0.5, 342, 0.82, 1.2);
discharge("knife_heavy_discharge_2", 0.5, 343, 0.76, 1.2);
