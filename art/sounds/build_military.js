// Weapons, impacts, feet, climber hydraulics, the long claw and hit confirmation: layered noise and struck metal.
// No swept sine and no lone tone. These replace the cues of the same name in the older scripts (synth.js leaves
// them to this one). Synthesis only, no recordings.  node art/sounds/build_military.js
const synth = require("./synth.js");
const { rate, tau, random, low, high, band, cyclic_noise, cyclic } = synth;
const render = (name, seconds, make, options = {}) => synth.render(name, seconds, make, { ...options, military: true });

// ─── Parts: each is (t, white) => sample, evened out so that a gain means the same for every one ───
const even = hz => 0.5 / (0.58 * Math.sqrt(Math.PI * Math.min(hz, rate / 4) / rate));
const env = (t, at, attack, decay) => t < at ? 0 : (1 - Math.exp(-(t - at) / attack)) * Math.exp(-(t - at) / decay);
const window = (t, from, to, edge = 0.01) => t < from || t > to ? 0 : Math.min(1, (t - from) / edge, (to - t) / edge);

// Weight: a burst of low noise, two poles.
function punch(at, hz, decay, gain, attack = 0.0015) {
	const a = low(hz), b = low(hz), k = gain * even(hz) * 1.3;
	return (t, white) => k * b(a(white)) * env(t, at, attack, decay);
}
// The edge of a shot or a break.
function crack(at, hz, decay, gain) {
	const f = high(hz);
	return (t, white) => gain * f(white) * env(t, at, 0.0001, decay);
}
// A band of noise: blast, grit, air.
function body(at, hz, q, decay, gain, attack = 0.0008) {
	const f = band(hz, q), k = gain * even(hz / q);
	return (t, white) => k * f(white) * env(t, at, attack, decay);
}
// Struck steel: many partials that agree with no scale, gone in milliseconds, under a tick of noise.
const RATIOS = [1, 1.47, 2.09, 2.56, 3.17, 3.86, 4.62, 5.43, 6.71];
function plate(at, hz, decay, gain, seed = 1) {
	const spread = random(seed * 977 + 5);
	const modes = RATIOS.map((r, i) => [hz * r * (1 + 0.05 * spread()), Math.PI * spread(), 1 / (1 + 0.35 * i), decay / (1 + 0.3 * i)]);
	const tick = band(Math.min(hz * 3.5, 9000), 0.8), k = even(hz * 3);
	return (t, white) => {
		const s = tick(white), u = t - at;
		if (u < 0) return 0;
		let sum = s * k * Math.exp(-u / 0.0025) * 0.9;
		for (const [f, phase, a, d] of modes) sum += 0.27 * a * Math.sin(tau * f * u + phase) * Math.exp(-u / d);
		return gain * sum * Math.min(1, u / 0.0003);
	};
}
// A geared actuator: noise chopped by the teeth going by, as fast as `teeth` a second.
function gears(from, to, hz, teeth, gain) {
	const f = band(hz, 1.6), body_ = band(hz * 0.36, 2), k = even(hz / 1.6), j = even(hz * 0.18);
	return (t, white) => {
		const s = f(white) * k + body_(white) * j * 0.8;
		const tooth = Math.exp(-((t * teeth) % 1) * 3.5);
		return gain * s * tooth * window(t, from, to);
	};
}
// Hydraulic or gas pressure let go.
function hiss(from, to, hz, gain) {
	const f = band(hz, 0.7), soft = low(hz * 1.6), k = even(hz / 0.7);
	return (t, white) => gain * k * soft(f(white)) * window(t, from, to, 0.008) * Math.exp(-Math.max(t - from, 0) / ((to - from) * 0.7));
}
// Something dragged: rough and uneven.
function drag(from, to, hz, gain, rough = 63) {
	const f = band(hz, 1.2), k = even(hz / 1.2);
	return (t, white) => gain * k * f(white) * window(t, from, to, 0.015)
		* (0.55 + 0.45 * Math.sin(tau * rough * t) * Math.sin(tau * rough * 0.37 * t));
}

function mix(name, seconds, parts, { drive = 1.3, ...options } = {}) {
	render(name, seconds, (next) => (t) => {
		const white = next();
		let sample = 0;
		for (const part of parts) sample += part(t, white);
		return Math.tanh(drive * sample) / drive;
	}, options);
}

// ─── Rifle ───
[0, 1, 2, 3].forEach((v) => {
	const s = [1, 0.95, 1.05, 0.98][v];
	mix(`gun/shot_${v + 1}`, 0.46, [crack(0, 2500, 0.006, 1.1), body(0, 1100 * s, 0.7, 0.028, 1), body(0, 320 * s, 0.9, 0.055, 0.9),
		punch(0, 150 * s, 0.075, 1.4), plate(0.038 + v * 0.001, 1150 * s, 0.012, 0.22, v + 1), plate(0.072, 820 * s, 0.014, 0.18, v + 9),
		body(0.04, 700, 0.6, 0.11, 0.2, 0.02)], { seed: 400 + v, peak: -1.2, fade: 0.08, drive: 2 });
});
[0, 1, 2].forEach((v) => {
	const s = [1, 0.94, 1.06][v];
	mix(`gun/remote_${v + 1}`, 0.9, [crack(0, 1600, 0.004, 0.55), body(0, 850 * s, 0.7, 0.035, 0.9), punch(0, 190 * s, 0.11, 1.4),
		body(0.02, 420, 0.6, 0.22, 0.45, 0.015), body(0.14, 700 * s, 0.7, 0.07, 0.35, 0.006), body(0.27, 520, 0.7, 0.09, 0.25, 0.008),
		body(0.43, 380, 0.7, 0.11, 0.17, 0.012)], { seed: 410 + v, peak: -1.5, fade: 0.12, drive: 1.8 });
});
mix("gun/shot_tail", 1.1, [body(0, 420, 0.6, 0.3, 0.8, 0.03), punch(0, 180, 0.28, 0.6, 0.03), body(0.09, 900, 0.7, 0.06, 0.4, 0.004),
	body(0.22, 700, 0.7, 0.08, 0.3, 0.006), body(0.4, 520, 0.7, 0.1, 0.2, 0.008)], { seed: 415, peak: -4, fade: 0.25 });

// ─── Sniper: slower, deeper, a long roll and a heavy action ───
[0, 1].forEach((v) => {
	const s = [1, 0.94][v];
	mix(`gun/sniper_${v + 1}`, 1.7, [crack(0, 1800, 0.012, 1.1), body(0, 750 * s, 0.6, 0.065, 1.1), body(0, 230 * s, 0.8, 0.13, 1.1),
		punch(0, 95 * s, 0.22, 1.8), plate(0.05, 620 * s, 0.03, 0.2, v + 3), body(0.03, 520, 0.5, 0.42, 0.5, 0.03),
		punch(0.19, 320, 0.09, 0.5, 0.008), punch(0.43, 260, 0.13, 0.4, 0.012), punch(0.78, 200, 0.18, 0.25, 0.02)],
		{ seed: 420 + v, peak: -1.2, fade: 0.2, drive: 2 });
	mix(`gun/sniper_remote_${v + 1}`, 2.05, [crack(0, 1200, 0.005, 0.45), body(0, 600 * s, 0.7, 0.06, 0.9), punch(0, 130 * s, 0.26, 1.8),
		body(0.02, 340, 0.6, 0.55, 0.45, 0.02), punch(0.25, 420, 0.09, 0.55, 0.01), punch(0.56, 320, 0.13, 0.42, 0.014),
		punch(0.98, 240, 0.18, 0.3, 0.02)], { seed: 430 + v, peak: -1.5, fade: 0.3, drive: 1.6 });
});

// ─── Pistol: short, dry, a hard slide ───
[0, 1, 2].forEach((v) => {
	const s = [1, 0.95, 1.05][v];
	mix(`gun/pistol_${v + 1}`, 0.26, [crack(0, 2800, 0.004, 1), body(0, 1700 * s, 0.8, 0.018, 1), body(0, 520 * s, 0.9, 0.03, 0.8),
		punch(0, 260 * s, 0.03, 1), plate(0.042, 1500 * s, 0.01, 0.3, v + 20), plate(0.068, 1150 * s, 0.012, 0.25, v + 30)],
		{ seed: 440 + v, peak: -1.2, fade: 0.03, drive: 1.8 });
	mix(`gun/pistol_remote_${v + 1}`, 0.55, [crack(0, 2000, 0.003, 0.5), body(0, 1300 * s, 0.8, 0.022, 1), punch(0, 320 * s, 0.045, 1.1),
		body(0.02, 800, 0.6, 0.09, 0.35, 0.008), body(0.13, 1000 * s, 0.8, 0.035, 0.3, 0.004)], { seed: 450 + v, peak: -1.5, fade: 0.08 });
});

// ─── What a bullet does, and the brass ───
[0, 1, 2].forEach((v) => {
	mix(`gun/impact_${v + 1}`, 0.26, [crack(0, 1800, 0.004, 0.9), body(0, 700 + 90 * v, 0.8, 0.03, 0.8), punch(0, 210, 0.035, 1),
		body(0.025 + 0.006 * v, 2600, 1.5, 0.008, 0.3), body(0.07 - 0.004 * v, 3400, 2, 0.006, 0.22), body(0.12 + 0.008 * v, 2100, 2, 0.008, 0.16)],
		{ seed: 460 + v, peak: -2, fade: 0.03 });
});
[0, 1].forEach((v) => {
	mix(`gun/casing_${v + 1}`, 0.42, [plate(0, 2100 + 130 * v, 0.022, 0.8, v + 40), punch(0, 500, 0.01, 0.4),
		plate(0.13 + 0.015 * v, 2250, 0.016, 0.42, v + 42), plate(0.215 + 0.02 * v, 2000, 0.012, 0.2, v + 44)], { seed: 470 + v, peak: -5 });
});

// ─── The blade: a torn rush of air; a hard bite on armour and stone ───
[0, 1, 2].forEach((v) => {
	const s = [1, 0.9, 1.1][v];
	const swing = (hz, q, at, width, gain) => {
		const f = band(hz * s, q), k = gain * even(hz / q);
		return (t, white) => k * f(white) * Math.exp(-(((t - at) / width) ** 2));
	};
	mix(`gun/knife_${v + 1}`, 0.24, [swing(1400, 1, 0.08, 0.03, 0.55), swing(3200, 1.4, 0.102, 0.022, 0.5), swing(420, 0.9, 0.092, 0.042, 0.5),
		drag(0.07, 0.14, 4800 * s, 0.12, 190)], { seed: 480 + v, peak: -4, fade: 0.02 });
});
[0, 1].forEach((v) => {
	const s = [1, 1.06][v];
	mix(`gun/knife_armour_${v + 1}`, 0.38, [crack(0, 3000, 0.004, 1), plate(0, 1250 * s, 0.05, 0.9, v + 50), punch(0, 240, 0.04, 0.9),
		drag(0.01, 0.1, 3600 * s, 0.4, 140)], { seed: 250 + v, peak: -2, drive: 1.8 });
	mix(`gun/knife_wall_${v + 1}`, 0.3, [crack(0, 2200, 0.004, 0.8), plate(0, 1900 * s, 0.014, 0.4, v + 55), punch(0, 280, 0.035, 0.8),
		drag(0.012, 0.17, 2600 * s, 0.45, 110)], { seed: 260 + v, peak: -3 });
	mix(`gun/knife_heavy_armour_${v + 1}`, 0.5, [crack(0, 1800, 0.005, 0.5), plate(0, 520 * s, 0.09, 1, v + 60), punch(0, 120, 0.11, 2),
		body(0, 330, 0.9, 0.06, 0.8), drag(0.015, 0.13, 900 * s, 0.25, 90)], { seed: 490 + v, peak: -1.5, drive: 2 });
	mix(`gun/knife_heavy_wall_${v + 1}`, 0.42, [crack(0, 1400, 0.005, 0.4), plate(0, 700 * s, 0.02, 0.5, v + 65), punch(0, 140, 0.09, 2),
		body(0.01, 600, 0.8, 0.06, 0.6), drag(0.02, 0.22, 800 * s, 0.3, 70)], { seed: 495 + v, peak: -2, drive: 1.8 });
});

// ─── Hit confirmation: short, dry, nothing that sings ───
[0, 1, 2, 3].forEach((v) => {
	const s = [1, 1.05, 0.95, 1.025][v];
	mix(`feedback/hit_${v}`, 0.075, [crack(0, 2600, 0.0015, 0.6), body(0, 1500 * s, 1.2, 0.008, 0.9), punch(0, 320, 0.014, 1),
		plate(0, 1800 * s, 0.006, 0.3, v + 70)], { seed: 500 + v, peak: -1.5, fade: 0.012, drive: 2 });
});
mix("feedback/headshot", 0.32, [crack(0, 1800, 0.004, 1), plate(0, 1350, 0.035, 0.8, 75), punch(0, 260, 0.04, 1.2), body(0.008, 2300, 1, 0.012, 0.6),
	plate(0.11, 2300, 0.018, 0.4, 76), plate(0.16, 1900, 0.014, 0.3, 77), body(0.1, 900, 0.8, 0.07, 0.25, 0.01)], { seed: 505, peak: -1, fade: 0.03 });
mix("feedback/eliminated", 0.5, [crack(0, 1100, 0.008, 0.8), punch(0, 120, 0.13, 1.8), plate(0, 430, 0.07, 0.8, 80), body(0.02, 1100, 0.8, 0.02, 0.8),
	body(0.05, 800, 0.8, 0.03, 0.6), plate(0.13, 900, 0.025, 0.35, 81), plate(0.2, 1400, 0.018, 0.25, 82), punch(0.09, 500, 0.1, 0.4, 0.01)],
	{ seed: 510, peak: -1, fade: 0.08, drive: 1.8 });
mix("feedback/knife_heavy_kill", 0.6, [crack(0, 900, 0.006, 0.5), punch(0, 90, 0.18, 2), plate(0, 310, 0.11, 0.8, 85), body(0.01, 420, 0.8, 0.09, 0.8),
	drag(0.05, 0.24, 650, 0.3, 47), punch(0.21, 200, 0.08, 0.8), plate(0.215, 520, 0.04, 0.35, 86)], { seed: 511, peak: -1, fade: 0.08, drive: 2 });
mix("feedback/hurt", 0.14, [punch(0, 230, 0.03, 1.4), body(0, 650, 0.9, 0.022, 0.8), crack(0, 2000, 0.002, 0.35), plate(0.004, 700, 0.012, 0.25, 88)],
	{ seed: 512, peak: -2, fade: 0.02, drive: 2 });
// Somebody else's frame going down: the weight, then the armour settling.
mix("feedback/death", 1.1, [punch(0, 180, 0.1, 1.4), plate(0, 380, 0.09, 0.7, 90), hiss(0.03, 0.5, 1500, 0.3), punch(0.34, 130, 0.14, 1.8),
	plate(0.34, 290, 0.1, 0.8, 91), plate(0.46, 640, 0.06, 0.45, 92), plate(0.6, 850, 0.04, 0.25, 93), drag(0.4, 0.75, 700, 0.2, 31)],
	{ seed: 513, peak: -1.5, fade: 0.1, drive: 1.6 });

// ─── Boots and frame ───
[0, 1, 2].forEach((v) => {
	const s = [1, 0.92, 1.08][v];
	mix(`feedback/step_${v}`, 0.18, [punch(0, 190 * s, 0.035, 1.5), plate(0, 340 * s, 0.022, 0.55, v + 100), body(0, 1400 * s, 0.8, 0.01, 0.5),
		plate(0.035 + 0.004 * v, 620 * s, 0.015, 0.3, v + 103), gears(0.05, 0.12, 1900, 210, 0.09)], { seed: 520 + v, peak: -3 });
});
mix("feedback/jump", 0.18, [punch(0, 240, 0.035, 1), gears(0.005, 0.11, 1500, 160, 0.45), hiss(0.01, 0.13, 2200, 0.35), plate(0.008, 520, 0.02, 0.4, 110)],
	{ seed: 525, peak: -3 });
mix("feedback/land", 0.3, [punch(0, 140, 0.08, 1.8), plate(0, 250, 0.05, 0.8, 111), body(0, 900, 0.8, 0.02, 0.6), plate(0.035, 640, 0.025, 0.35, 112),
	hiss(0.02, 0.2, 1400, 0.25)], { seed: 526, peak: -2, drive: 1.6 });
mix("jetpack/thud", 0.45, [punch(0, 90, 0.13, 2), plate(0, 190, 0.09, 0.9, 113), crack(0, 1600, 0.004, 0.4), body(0, 500, 0.8, 0.05, 0.7),
	plate(0.05, 520, 0.035, 0.4, 114), hiss(0.03, 0.3, 1700, 0.35), gears(0.18, 0.3, 1100, 120, 0.2)], { seed: 527, peak: -1.5, drive: 1.8 });
mix("feedback/catch", 0.2, [crack(0, 2200, 0.003, 0.7), plate(0, 800, 0.03, 0.8, 115), punch(0, 260, 0.035, 1), plate(0.022, 1300, 0.014, 0.35, 116),
	drag(0.03, 0.11, 2200, 0.2, 90)], { seed: 528, peak: -2 });
mix("feedback/scrape", 0.18, [drag(0, 0.16, 1700, 0.6, 83), drag(0, 0.14, 3900, 0.3, 131), punch(0, 300, 0.03, 0.5)], { seed: 529, peak: -4, fade: 0.03 });
mix("feedback/dash", 0.28, [punch(0, 210, 0.045, 1.4), hiss(0, 0.24, 1900, 0.8), hiss(0, 0.18, 620, 0.4), plate(0.004, 460, 0.025, 0.5, 117),
	gears(0.02, 0.16, 1200, 190, 0.2)], { seed: 530, peak: -2 });
mix("feedback/leap", 0.3, [punch(0, 150, 0.07, 1.6), body(0, 2400, 0.6, 0.03, 0.8), hiss(0.005, 0.25, 1100, 0.6), plate(0, 390, 0.03, 0.6, 118)],
	{ seed: 531, peak: -1.5, drive: 1.5 });

// ─── Climber: hardened claws and the hydraulics behind them ───
["brick", "concrete", "steel"].forEach((surface, m) => {
	for (let v = 0; v < 3; v++) {
		const s = [1, 0.95, 1.05][v], seed = 540 + m * 10 + v;
		const parts = [punch(0, 160 * s, 0.05, 1.4), plate(0, 560 * s, 0.018, 0.55, seed), gears(0.03, 0.11, 1300, 140, 0.12)];
		if (surface === "brick") parts.push(body(0, 900 * s, 0.8, 0.025, 1), body(0.03, 2100, 1.4, 0.008, 0.3), body(0.06, 1600, 1.4, 0.01, 0.22));
		else if (surface === "concrete") parts.push(crack(0, 2000, 0.005, 0.9), body(0, 1700 * s, 0.8, 0.018, 0.8), drag(0.02, 0.09, 2400, 0.18, 120));
		else parts.push(crack(0, 3000, 0.003, 0.6), plate(0, 920 * s, 0.075, 0.8, seed + 5), plate(0.006, 1500 * s, 0.035, 0.3, seed + 7));
		mix(`climber/claw_${surface}_${v}`, 0.27, parts, { seed, peak: -1.5, drive: 1.6 });
	}
});
[0, 1, 2].forEach((v) => {
	const s = [1, 0.93, 1.08][v];
	mix(`climber/servo_${v}`, 0.17, [gears(0, 0.13, 1250 * s, 150 * s, 0.6), hiss(0, 0.13, 2300, 0.2), plate(0.122, 900 * s, 0.01, 0.35, v + 120),
		punch(0.122, 300, 0.012, 0.4)], { seed: 570 + v, peak: -5 });
});
mix("climber/reach", 0.14, [punch(0, 300, 0.02, 0.8), hiss(0, 0.11, 2600, 0.7), gears(0, 0.1, 1900, 320, 0.45), plate(0.108, 1100, 0.012, 0.6, 123)],
	{ seed: 573, peak: -3 });
mix("climber/snap_back", 0.32, [gears(0, 0.09, 1700, 290, 0.45), drag(0, 0.09, 2900, 0.25, 110), punch(0.11, 180, 0.05, 1.4), plate(0.11, 520, 0.045, 0.8, 124),
	plate(0.137, 560, 0.035, 0.6, 125), hiss(0.12, 0.28, 1300, 0.2)], { seed: 574, peak: -1.5 });
mix("climber/transfer_hit", 0.5, [crack(0, 2000, 0.005, 0.8), punch(0, 110, 0.12, 2), plate(0, 420, 0.1, 0.8, 126), plate(0.013, 470, 0.085, 0.7, 127),
	body(0, 1100, 0.7, 0.03, 0.8), hiss(0.05, 0.3, 1500, 0.25)], { seed: 575, peak: -1.5, drive: 1.8 });
mix("climber/release", 0.2, [plate(0, 1300, 0.012, 0.5, 128), hiss(0.004, 0.15, 2400, 0.5), drag(0.012, 0.12, 1800, 0.4, 76)], { seed: 576, peak: -5 });
mix("climber/settle", 0.32, [punch(0, 150, 0.07, 1.6), plate(0.012, 620, 0.02, 0.5, 129), plate(0.036, 780, 0.015, 0.32, 130),
	plate(0.066, 700, 0.012, 0.2, 131), hiss(0.01, 0.22, 1500, 0.25)], { seed: 577 });
mix("climber/corner", 0.36, [gears(0, 0.14, 1400, 170, 0.35), plate(0.1, 700, 0.025, 0.7, 132), punch(0.1, 240, 0.03, 0.9), plate(0.19, 640, 0.022, 0.55, 133),
	punch(0.19, 160, 0.06, 1.1), hiss(0.2, 0.33, 1600, 0.15)], { seed: 578 });
mix("climber/mantle", 0.45, [gears(0, 0.25, 900, 95, 0.55), hiss(0, 0.24, 1700, 0.3), punch(0.26, 120, 0.1, 2), plate(0.26, 340, 0.06, 0.8, 134),
	body(0.26, 1200, 0.8, 0.02, 0.5), gears(0.29, 0.38, 1200, 130, 0.15)], { seed: 579 });

// ─── Jetpack odds ───
mix("jetpack/sputter", 0.6, [[0, 1], [0.085, 0.75], [0.2, 0.5], [0.34, 0.3]].flatMap(([at, g], i) => [punch(at, 170, 0.04, 1.6 * g),
	body(at, 700, 0.8, 0.02, 0.6 * g), plate(at, 800, 0.008, 0.2 * g, 140 + i)]), { seed: 580, drive: 1.6 });
mix("jetpack/cough", 0.3, [plate(0, 1200, 0.01, 0.5, 145), body(0, 800, 0.8, 0.02, 0.5), punch(0.095, 160, 0.06, 1.6), body(0.095, 450, 0.8, 0.05, 0.7, 0.006)],
	{ seed: 581, peak: -4 });
mix("jetpack/recharge", 0.12, [plate(0, 1600, 0.006, 0.6, 146), punch(0, 500, 0.008, 0.4), plate(0.02, 1100, 0.01, 0.8, 147), punch(0.02, 350, 0.012, 0.6)],
	{ seed: 582, peak: -7 });
mix("jetpack/shift", 0.44, [plate(0, 1300, 0.012, 0.5, 148), gears(0.02, 0.25, 1100, 130, 0.45), drag(0.02, 0.25, 2000, 0.15, 47), punch(0.26, 200, 0.04, 1),
	plate(0.26, 560, 0.04, 0.8, 149), body(0.29, 500, 0.7, 0.08, 0.5, 0.02)], { seed: 583 });

// ─── The long claw ───
mix("claw/fire", 0.45, [crack(0, 1500, 0.006, 0.8), punch(0, 130, 0.09, 1.8), plate(0, 480, 0.04, 0.6, 150), hiss(0.008, 0.36, 2100, 0.7),
	gears(0.02, 0.4, 2600, 260, 0.2)], { seed: 590, peak: -1.5, drive: 1.6 });
mix("claw/latch", 0.45, [crack(0, 2400, 0.005, 1), punch(0, 150, 0.08, 1.7), plate(0, 680, 0.09, 0.9, 151), body(0, 1900, 0.9, 0.02, 0.7),
	plate(0.055, 1050, 0.025, 0.45, 152), drag(0.06, 0.16, 2200, 0.2, 90)], { seed: 591, peak: -1.2, drive: 1.8 });
mix("claw/break", 0.7, [crack(0, 1200, 0.009, 1.2), punch(0, 110, 0.12, 1.8), plate(0, 830, 0.07, 0.7, 153), drag(0.02, 0.3, 3100, 0.35, 57),
	plate(0.09, 1500, 0.025, 0.4, 154), plate(0.19, 1200, 0.02, 0.3, 155), body(0.05, 700, 0.7, 0.12, 0.4)], { seed: 592, peak: -1.2, drive: 1.8 });
mix("claw/miss", 0.5, [plate(0, 900, 0.012, 0.3, 156), gears(0.01, 0.36, 1700, 230, 0.55), drag(0.01, 0.34, 2700, 0.25, 71), punch(0.39, 180, 0.04, 1.3),
	plate(0.39, 520, 0.04, 0.7, 157)], { seed: 593, peak: -2 });
// Loops, one second: whole numbers of teeth and flutters, over noise that wraps.
function loop(name, hz, teeth, flutter, seed) {
	render(name, 1, (next) => {
		const white = cyclic_noise(rate, next);
		const bright = cyclic(white, band(hz, 1.4)), low_ = cyclic(white, band(hz * 0.28, 1.5));
		return (t, i) => {
			const tooth = Math.exp(-((t * teeth) % 1) * 2.8);
			return (bright[i] * 0.5 + low_[i] * 0.4) * (0.25 + tooth) * (0.85 + 0.15 * Math.sin(tau * flutter * t));
		};
	}, { loop: true, peak: -3, seed });
}
loop("claw/cable_loop", 2400, 190, 11, 594); // wire running off the drum
loop("claw/reel_loop", 1100, 88, 7, 595); // the winch hauling it back

// ─── Menus: a detent, a latch closing, a latch letting go. Dry, over in a moment ───
mix("ui/move", 0.04, [body(0, 2200, 1.5, 0.004, 0.8), plate(0, 1700, 0.003, 0.25, 160)], { seed: 600, peak: -6, fade: 0.008 });
mix("ui/confirm", 0.11, [crack(0, 2500, 0.0015, 0.5), plate(0, 1100, 0.008, 0.6, 161), punch(0, 300, 0.012, 1),
	plate(0.035, 850, 0.012, 0.8, 162), punch(0.035, 220, 0.018, 1)], { seed: 601, peak: -3, fade: 0.012 });
mix("ui/back", 0.1, [plate(0, 800, 0.009, 0.6, 163), punch(0, 200, 0.02, 1.2), body(0.028, 900, 0.8, 0.012, 0.6)],
	{ seed: 602, peak: -4, fade: 0.012 });

// ─── Going down and coming back ───
// Your own frame fails: a blow to the casing, pressure bleeding off, the weight hitting the ground.
mix("feedback/own_death", 0.9, [crack(0, 1500, 0.005, 0.7), punch(0, 140, 0.11, 1.8), plate(0, 460, 0.06, 0.6, 170), hiss(0.04, 0.55, 1200, 0.4),
	punch(0.3, 90, 0.16, 2), plate(0.3, 240, 0.08, 0.7, 171), drag(0.32, 0.6, 500, 0.15, 29)], { seed: 603, peak: -1.5, fade: 0.12, drive: 1.6 });
// Back on your feet: locks shut one after another and the actuators take the weight.
mix("feedback/respawn", 0.6, [plate(0, 900, 0.015, 0.5, 172), punch(0, 260, 0.02, 0.8), gears(0.04, 0.3, 1100, 120, 0.35), plate(0.14, 700, 0.02, 0.55, 173),
	plate(0.32, 520, 0.04, 0.8, 174), punch(0.32, 130, 0.07, 1.6), hiss(0.34, 0.55, 1800, 0.25)], { seed: 604, peak: -3, fade: 0.06 });

// ─── Rifle reload: the CC0 recordings (art/audio/src), with a dull seat of noise and steel on their loudest moment ───
const fs = require("node:fs");
const path = require("node:path");
function recording(name) {
	const b = fs.readFileSync(path.join(__dirname, "../audio/src", name + ".wav"));
	const x = [];
	for (let at = 12; at < b.length;) {
		const id = b.toString("ascii", at, at + 4), size = b.readUInt32LE(at + 4);
		if (id === "data") for (let i = 0; i < size; i += 2) x.push(b.readInt16LE(at + 8 + i) / 32768);
		at += 8 + size + (size & 1);
	}
	const top = x.reduce((most, v) => Math.max(most, Math.abs(v)), 0);
	return x.map(v => v / top);
}
[["reload_out", -3, 0.5, 51], ["reload_in", -1.5, 0.9, 52], ["reload_bolt", -1.5, 0.7, 53]].forEach(([name, peak, weight, seed]) => {
	const clip = recording(name);
	const at = Math.max(0, clip.findIndex(v => Math.abs(v) > 0.5) / rate - 0.001);
	const seat = [punch(at, 240, 0.025, 1.2), body(at, 900, 0.9, 0.012, 0.5), plate(at, 640, 0.014, 0.3, seed)];
	render("gun/" + name, Math.max(clip.length / rate, at + 0.2), (next) => (t, i) => {
		const white = next();
		let thunk = 0;
		for (const part of seat) thunk += part(t, white);
		return 0.75 * (clip[i] || 0) + weight * Math.tanh(1.5 * thunk) / 1.5;
	}, { seed, peak, fade: 0.02 });
});

// ─── Movement techniques ───
// Coasting: the valve slams, the turbine's last clatter, then only air past the frame.
mix("jetpack/coast", 0.6, [plate(0, 700, 0.03, 0.8, 180), punch(0, 180, 0.04, 1.3), gears(0.02, 0.22, 900, 60, 0.3), body(0.05, 650, 0.7, 0.22, 0.35, 0.04)],
	{ seed: 610, peak: -2, fade: 0.08 });
// A skid landing: the weight, then plated boots dragged across stone.
mix("jetpack/skid", 0.65, [punch(0, 130, 0.08, 1.8), plate(0, 300, 0.05, 0.6, 181), drag(0.02, 0.55, 1500, 0.55, 74), drag(0.02, 0.5, 3800, 0.25, 127),
	body(0.02, 450, 0.8, 0.25, 0.4, 0.02)], { seed: 611, peak: -2, fade: 0.08 });
// The brake that kicks: a gas charge against the motion and the frame taking it.
mix("jetpack/brake_kick", 0.4, [crack(0, 1400, 0.006, 0.8), punch(0, 110, 0.1, 2), body(0, 800, 0.7, 0.05, 1), hiss(0.01, 0.3, 1500, 0.6),
	plate(0.06, 420, 0.04, 0.5, 182)], { seed: 612, peak: -1.5, drive: 1.8 });
// A wound cable let go: the pawl flies off, the drum rattles, the wire snaps straight.
mix("claw/release", 0.4, [plate(0, 1400, 0.012, 0.7, 183), punch(0, 250, 0.025, 1), gears(0.015, 0.2, 2200, 310, 0.5), crack(0.2, 2200, 0.004, 0.8),
	plate(0.2, 620, 0.05, 0.7, 184), drag(0.21, 0.36, 3000, 0.2, 90)], { seed: 613, peak: -2 });
// The claw guard on stone: a spray of hard grains.
mix("claw/spark", 0.25, [crack(0, 3500, 0.004, 1), crack(0.03, 4500, 0.002, 0.6), crack(0.055, 3000, 0.003, 0.7), crack(0.09, 5000, 0.002, 0.45),
	drag(0, 0.2, 4200, 0.45, 170), plate(0, 2600, 0.008, 0.35, 185), punch(0, 320, 0.015, 0.6)], { seed: 614, peak: -3 });

// A bullet on a hardened arm: a hard strike, the forging ringing for a moment, fragments off it.
mix("claw/guard", 0.34, [crack(0, 2800, 0.003, 1), plate(0, 1750, 0.075, 0.9, 190), plate(0, 640, 0.05, 0.5, 191), punch(0, 300, 0.02, 0.8),
	crack(0.035, 4500, 0.002, 0.3), crack(0.07, 3800, 0.002, 0.2)], { seed: 620, peak: -1.5, fade: 0.04, drive: 1.6 });
// The piton: a blade driven into masonry.
mix("jetpack/piton", 0.4, [crack(0, 1800, 0.005, 1), punch(0, 160, 0.07, 1.8), plate(0, 900, 0.06, 0.8, 192), body(0.005, 1400, 0.8, 0.03, 0.6),
	drag(0.02, 0.14, 2200, 0.25, 100)], { seed: 621, peak: -1.5, drive: 1.8 });
// The locked cable going taut.
mix("claw/cable_catch", 0.45, [crack(0, 2000, 0.004, 0.7), punch(0, 140, 0.1, 2), plate(0, 480, 0.08, 0.8, 193), plate(0.03, 1200, 0.03, 0.4, 194),
	drag(0.04, 0.32, 700, 0.35, 37)], { seed: 622, peak: -1.5, drive: 1.6 });
// The winch under load: slow heavy teeth and a groaning drum.
loop("claw/winch_loop", 620, 46, 5, 623);
