// The weapon draws, piece by piece, and the heavy knife stab, for game/audio/gun. Synthesis only, no recordings.
// A draw cue is one moment of game/combat/weapons/assembly.gd (Assembly.SOUNDS) and is named as there, except the
// knife's three segments, which rise one after another. node art/sounds/build_assembly.js
const { tau, low, band, sweep, modes, thump, motor, grains, render } = require("./synth.js");

// As in build_weapons.js.
const env = (t, decay, attack = 0.0005, at = 0) => t < at ? 0 : (1 - Math.exp(-(t - at) / attack)) * Math.exp(-(t - at) / decay);
const run = (t, from, to, edge = 0.012) => t < from || t > to ? 0 : Math.min(1, (t - from) / edge, (to - t) / edge);

function clack(at, spot, gain, ringing = 1) {
	const snap = band(3200 * spot, 1);
	return (t, white) => {
		const u = t - at, s = snap(white);
		if (u < 0) return 0;
		return gain * (s * Math.exp(-u / 0.004) * 0.8 + modes(u, [[820 * spot, 0.5, 0.022 * ringing],
			[1690 * spot, 0.4, 0.016 * ringing], [2750 * spot, 0.25, 0.012 * ringing], [4100 * spot, 0.1, 0.008 * ringing]]));
	};
}

function slide(from, to, hz, gain) {
	const grit = band(hz, 1.1);
	return (t, white) => gain * grit(white) * run(t, from, to) * (0.6 + 0.4 * Math.sin(2 * Math.PI * 70 * t));
}

// A servo under load: a motor gliding from hz0 to hz1, its gear mesh fluttering at mesh Hz, over a soft-edged run.
function servo(from, to, hz0, hz1, mesh, gain, edge = 0.008) {
	return (t) => t < from || t > to ? 0
		: motor(t - from, to - from, hz0, hz1) * (0.6 + 0.4 * (0.5 + 0.5 * Math.sin(tau * mesh * (t - from)))) * run(t, from, to, edge) * gain;
}

// The knife's powered hum at hz: a tone with harmonics that wobbles a little, in a soft-edged window.
function hum(from, to, hz, gain, edge = 0.012) {
	return (t) => t < from || t > to ? 0
		: (Math.sin(tau * hz * t) + 0.5 * Math.sin(tau * 2 * hz * t + 0.3) + 0.22 * Math.sin(tau * 3 * hz * t + 1.1)
			+ 0.1 * Math.sin(tau * 4 * hz * t + 0.6)) * (0.84 + 0.16 * Math.sin(tau * 6 * t)) * run(t, from, to, edge) * gain;
}

// Clicks of a ratchet, one at each time.
function ratchet(times, gain, decay = 0.0025) {
	const tick = band(2600, 1.2);
	return (t, white) => gain * tick(white) * grains(t, times, decay);
}

const parts = (...list) => (next) => (t) => {
	const white = next();
	let sample = 0;
	for (const part of list) sample += part(t, white);
	return sample;
};
const weight = (at, hz0, hz1, decay, gain) => (t) => gain * thump(t - at, hz0, hz1, decay);
const ring = (at, partials) => (t) => t < at ? 0 : modes(t - at, partials);

// ─── The draws ───────────────────────────────────────────────────────────────
// Each file starts at its moment. The gaps between moments are short (18 ms from the rifle's barrel to its
// magazine), so the cues are brief and only the last lock of a weapon rings out; the knife's hum is the one
// thing that carries from a cue into the next.

// Rifle: 0.107 s from the unfold to the stock, 0.071 to the barrel, 0.018 to the magazine, 0.047 to the lock.
// Levels sit with the reload steps of build_weapons.js (peak -2.5 dBFS, RMS -18 to -23): a lock is a short
// transient at full level, an unfold's servo and the knife's hum stay under their clicks.
const cue = (name, seconds, seed, level, ...list) => render("gun/" + name, seconds, parts(...list), { seed, ...level });
const loud = db => 10 ** (db / 20); // render takes an RMS cap as a share of full scale
const LOCK = { peak: -3.5 }, UNFOLD = { peak: -5 };
// An unfold leads with the latch letting go; the servo that swings the parts out runs under it.
cue("rifle_unfold", 0.17, 300, UNFOLD, clack(0, 1.2, 1, 0.5), weight(0.004, 110, 60, 0.05, 0.3),
	servo(0.004, 0.1, 120, 210, 31, 0.17), slide(0.01, 0.09, 1300, 0.1));
cue("rifle_stock_lock", 0.2, 301, LOCK, weight(0, 120, 55, 0.045, 0.9), clack(0, 0.8, 0.9, 1.4),
	ring(0, [[240, 0.3, 0.03], [410, 0.2, 0.025]]));
cue("rifle_barrel_lock", 0.1, 302, LOCK, clack(0, 1.05, 0.8, 0.7), weight(0, 150, 70, 0.03, 0.6), clack(0.016, 1.3, 0.3, 0.5));
cue("rifle_magazine_seat", 0.16, 303, LOCK, slide(0, 0.018, 1800, 0.5), weight(0.018, 170, 60, 0.04, 1), clack(0.018, 0.7, 0.8),
	ring(0.018, [[190, 0.3, 0.05, -400], [380, 0.15, 0.04]]));
cue("rifle_lock", 0.26, 304, { peak: -3 }, weight(0, 95, 45, 0.07, 1.1), clack(0, 0.9, 1, 1.6), clack(0.03, 1.25, 0.45, 0.8),
	servo(0.035, 0.13, 160, 130, 44, 0.14), ring(0, [[310, 0.25, 0.06]]));

// Sniper: heavier. 0.234 s from the unfold to the magazine, then 0.046 between locks and 0.014 to the last.
cue("sniper_unfold", 0.22, 310, UNFOLD, clack(0, 0.7, 1, 1.2), weight(0.004, 80, 45, 0.08, 0.35),
	servo(0.004, 0.16, 85, 150, 23, 0.2), slide(0.01, 0.14, 800, 0.12));
cue("sniper_magazine_seat", 0.2, 311, { peak: -3 }, slide(0, 0.03, 700, 0.4), weight(0.03, 100, 42, 0.08, 1.5), clack(0.03, 0.55, 0.9, 1.8),
	ring(0.03, [[120, 0.35, 0.09, -250], [250, 0.15, 0.06]]));
cue("sniper_barrel_lock", 0.16, 312, { peak: -3 }, clack(0, 0.75, 1, 1.6), weight(0, 110, 50, 0.05, 0.9), ring(0, [[210, 0.3, 0.05]]));
cue("sniper_scope_lock", 0.18, 313, LOCK, clack(0, 1.3, 0.7, 1), clack(0.012, 1.5, 0.5, 0.8), weight(0, 170, 80, 0.03, 0.5),
	ring(0, [[2600, 0.1, 0.05]]));
cue("sniper_bipod_lock", 0.12, 314, LOCK, clack(0, 0.95, 0.8, 0.9), clack(0.014, 1, 0.7, 0.9), weight(0, 140, 60, 0.035, 0.7));
cue("sniper_lock", 0.3, 315, { peak: -2.5 }, weight(0, 70, 38, 0.1, 1.3), clack(0, 0.55, 1, 2.2), clack(0.035, 0.8, 0.5, 1.4),
	servo(0.04, 0.16, 110, 90, 19, 0.17), ring(0, [[150, 0.3, 0.12], [330, 0.2, 0.09]]));

// Pistol: quick. 0.108 s from the unfold to the slide, 0.078 to the lock.
cue("pistol_unfold", 0.1, 320, UNFOLD, clack(0, 1.5, 1, 0.6), weight(0.003, 180, 90, 0.025, 0.25), servo(0.003, 0.06, 240, 420, 55, 0.14));
cue("pistol_slide_snap", 0.12, 321, LOCK, slide(0, 0.012, 2800, 0.5), clack(0.012, 1.35, 1, 0.8), weight(0.012, 210, 90, 0.025, 0.8),
	ring(0.012, [[2200, 0.15, 0.03]]));
cue("pistol_lock", 0.16, 322, LOCK, weight(0, 150, 65, 0.04, 0.8), clack(0, 1.15, 0.9, 1.2), clack(0.02, 1.4, 0.4, 0.6));

// Knife: a powered hum that climbs with each segment. 0.061 s from the unfold to the first segment, then
// 0.043, 0.039 and 0.028. Every file's hum outlasts the next moment a little, so the hum never drops out.
const BLADE = { peak: -7, rms: loud(-20) };
cue("knife_unfold", 0.1, 330, BLADE, clack(0, 1.3, 0.45, 0.5), hum(0.004, 0.085, 160, 0.3), weight(0.003, 140, 70, 0.025, 0.35));
[[1, 0.075, 220, 331], [2, 0.07, 300, 332], [3, 0.065, 400, 333]].forEach(([segment, seconds, hz, seed]) => {
	cue(`knife_segment_${segment}`, seconds, seed, BLADE, clack(0, 1.5 + 0.1 * segment, 0.6, 0.6), ratchet([0, 0.007, 0.013], 0.5),
		hum(0.002, seconds - 0.012, hz, 0.32));
});
cue("knife_lock", 0.22, 334, { peak: -4 }, clack(0, 1, 0.9, 1.5), weight(0, 130, 60, 0.04, 0.7), clack(0.012, 1.25, 0.5, 1.1),
	hum(0, 0.045, 560, 0.3, 0.003), ring(0, [[3100, 0.12, 0.06]]));

// ─── The heavy stab ──────────────────────────────────────────────────────────
// The stab lands KNIFE_HEAVY_HIT_DELAY (0.30 s) after the press: wound up at 0.232 s, then hammered home.

[0, 1].forEach((variant) => {
	const spot = [1, 0.95][variant];
	// Wind-up: the arm's weight shifts back, the actuator hauls it up under load, the ratchet runs out.
	render(`gun/knife_heavy_windup_${variant + 1}`, 0.24, (next) => {
		const pull = sweep(), ticks = band(2600, 1.2);
		return (t) => {
			const white = next(), u = Math.min(t / 0.2, 1);
			const actuator = motor(t, 0.2, 60, 140) * (0.55 + 0.45 * (0.5 + 0.5 * Math.sin(tau * 27 * t)))
				* env(t, 0.6, 0.02) * Math.min(1, Math.max(0, (0.225 - t) / 0.04)) * 0.7;
			const teeth = ticks(white) * grains(t, [0.03, 0.06, 0.085, 0.105, 0.12, 0.133, 0.144, 0.153, 0.16, 0.166, 0.171], 0.0025) * 0.45;
			// The blade drawn back through the air, and the tension with it.
			const air = pull(white, (500 + 1700 * u) * spot, 1.5) * Math.min(1, t / 0.02) * (t < 0.2 ? (t / 0.2) ** 1.5 : Math.max(0, (0.225 - t) / 0.025)) * 0.5;
			return thump(t, 95 * spot, 50, 0.06, 2.5) * 0.7 + actuator + teeth + air;
		};
	}, { seed: 340 + variant, peak: -4, rms: loud(-17) });
	// Thrust: a fat whoosh that peaks as the blade arrives, the body's weight behind it.
	render(`gun/knife_heavy_thrust_${variant + 1}`, 0.14, (next) => {
		const whoosh = sweep();
		return (t) => {
			const white = next();
			const air = whoosh(white, 220 * 6 ** Math.min(t / 0.07, 1) * spot, 1.6) * (1 - Math.exp(-t / 0.025)) * Math.exp(-Math.max(t - 0.07, 0) / 0.035) * 0.9;
			const drive = motor(t, 0.07, 150, 330) * run(t, 0.01, 0.095, 0.01) * 0.35;
			return air + thump(t - 0.015, 120 * spot, 48, 0.07, 3) * 0.8 + drive + modes(t, [[3400 * spot, 0.03, 0.04, 0, 0.05]]);
		};
	}, { seed: 350 + variant, peak: -3, rms: loud(-16) });
	// On armour: the point goes through the plate, which gives and rings low and long.
	render(`gun/knife_heavy_armour_${variant + 1}`, 0.45, (next) => {
		const crunch = band(1300, 0.6), tear = band(2500, 1.2);
		return (t) => {
			const white = next();
			const tearing = crunch(white) * (0.8 * Math.exp(-t / 0.02) + grains(t, [0.012, 0.03, 0.052, 0.08, 0.11], 0.012) * 0.6) * 0.9
				+ tear(white) * run(t, 0.015, 0.16) * Math.exp(-(t - 0.015) / 0.06) * (0.6 + 0.4 * Math.abs(Math.sin(tau * 140 * t))) * 0.4;
			return thump(t, 80 * spot, 34, 0.13, 3) * 1.2 + tearing
				+ modes(t, [[290 * spot, 0.45, 0.16], [610 * spot, 0.3, 0.12], [1040 * spot, 0.22, 0.09], [1810 * spot, 0.12, 0.06]]);
		};
	}, { seed: 360 + variant, peak: -2 });
	// On a wall: a dull heavy stab, grit and a long scrape.
	render(`gun/knife_heavy_wall_${variant + 1}`, 0.35, (next) => {
		const stab = low(1300), scrape = band(1900 * spot, 1.3), grit = band(3200, 1.4);
		return (t) => {
			const white = next();
			return thump(t, 105 * spot, 40, 0.1, 2.6) + stab(white) * env(t, 0.025) * 1.6
				+ grit(white) * grains(t, [0.02, 0.045, 0.07, 0.1, 0.14], 0.006) * 0.35
				+ scrape(white) * run(t, 0.03, 0.27) * Math.exp(-(t - 0.03) / 0.09) * (0.5 + 0.5 * Math.abs(Math.sin(tau * 170 * t))) * 0.7
				+ modes(t, [[1400 * spot, 0.2, 0.03]]);
		};
	}, { seed: 370 + variant, peak: -2.5 });
	// Heard from away, as the stab lands (match_scene.gd plays it with the shot): the edge is gone; the
	// whoosh of the blade arriving and the deep blow stay.
	render(`gun/knife_heavy_remote_${variant + 1}`, 0.3, (next) => {
		const soft = low(2800), whoosh = band(700, 0.6), crunch = band(900, 0.6);
		return (t) => {
			const white = next(), b = t - 0.045;
			const air = whoosh(white) * (1 - Math.exp(-t / 0.012)) * Math.exp(-Math.max(t - 0.045, 0) / 0.04) * 1.1;
			const blow = b < 0 ? 0 : thump(b, 90 * spot, 36, 0.12, 2.6) * 1.1 + crunch(white) * Math.exp(-b / 0.03) * 0.8;
			return soft(air + blow);
		};
	}, { seed: 380 + variant, peak: -3, rms: loud(-17), fade: 0.03 });
});

// The back hit that kills (hit_audio.gd's confirmation, in place of eliminated): the point goes through, the
// guard lands on the plate, and the body's weight comes off it and drops.
render("feedback/knife_heavy_kill", 0.55, (next) => {
	const tear = band(1000, 0.7), floor = low(500);
	return (t) => {
		const white = next(), d = t - 0.3;
		const through = thump(t, 70, 28, 0.16, 3) * 1.3
			+ tear(white) * (Math.exp(-t / 0.03) + grains(t, [0.02, 0.045, 0.075], 0.015) * 0.7) * 0.9
			+ modes(t, [[210, 0.4, 0.12], [430, 0.25, 0.09]]);
		const guard = clack(0.09, 0.6, 0.7, 2)(t, white) + weight(0.09, 100, 50, 0.05, 0.6)(t);
		const drop = d < 0 ? 0 : thump(d, 58, 30, 0.13, 2.5) * 0.8 + floor(white) * env(d, 0.05, 0.004) * 1.2;
		return through + guard + drop;
	};
}, { seed: 390, peak: -1.5, rms: loud(-15) });
