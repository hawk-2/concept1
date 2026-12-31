// Sniper, pistol, knife, weapon switching and the heavy casing for game/audio/gun. Synthesis only, no recordings.
// node art/sounds/build_weapons.js
const { rate, pole, low, high, band, sweep, modes, thump, render } = require("./synth.js");

// A burst: silent before `at`, then up over `attack` and away over `decay`.
const env = (t, decay, attack = 0.0005, at = 0) => t < at ? 0 : (1 - Math.exp(-(t - at) / attack)) * Math.exp(-(t - at) / decay);
// A window from `from` to `to` with soft ends, for parts that slide.
const run = (t, from, to, edge = 0.012) => t < from || t > to ? 0 : Math.min(1, (t - from) / edge, (to - t) / edge);

// Metal on metal: a click of noise and the part's own partials, from `at` on.
function clack(at, spot, gain, ringing = 1) {
	const snap = band(3200 * spot, 1);
	return (t, white) => {
		const u = t - at, s = snap(white);
		if (u < 0) return 0;
		return gain * (s * Math.exp(-u / 0.004) * 0.8 + modes(u, [[820 * spot, 0.5, 0.022 * ringing],
			[1690 * spot, 0.4, 0.016 * ringing], [2750 * spot, 0.25, 0.012 * ringing], [4100 * spot, 0.1, 0.008 * ringing]]));
	};
}

// A part sliding in its rails: rough noise that flutters.
function slide(from, to, hz, gain) {
	const grit = band(hz, 1.1);
	return (t, white) => gain * grit(white) * run(t, from, to) * (0.6 + 0.4 * Math.sin(2 * Math.PI * 70 * t));
}

// Mixes the parts, all fed by one noise source.
const parts = (...list) => (next) => (t) => {
	const white = next();
	let sample = 0;
	for (const part of list) sample += part(t, white);
	return sample;
};
const weight = (at, hz0, hz1, decay, gain) => (t) => gain * thump(t - at, hz0, hz1, decay);

// ─── Sniper ───────────────────────────────────────────────────────────────────

[0, 1].forEach((variant) => {
	const spot = [1, 0.95][variant];
	// Own shot: crack, a deep blast, a long rolling tail and the receiver ringing.
	render(`gun/sniper_${variant + 1}`, 1.6, (next) => {
		const crack = high(1800), blast = band(850 * spot, 0.6), roll = low(1100), deep = low(260);
		return (t) => {
			const white = next();
			const body = thump(t, 135 * spot, 36, 0.19, 3) * 1.2 + deep(white) * env(t, 0.12) * 3;
			const top = crack(white) * env(t, 0.012, 0.0002) * 0.8 + blast(white) * env(t, 0.06) * 1.6;
			const tail = roll(white, pole(300 + 1500 * Math.exp(-t / 0.2))) * env(t, 0.42, 0.03, 0.03)
				* (1 + 0.8 * env(t, 0.06, 0.008, 0.19) + 0.6 * env(t, 0.08, 0.01, 0.41)) * 0.9;
			const ringing = modes(t, [[643 * spot, 0.11, 0.3, 0, 0.035], [1213 * spot, 0.09, 0.24, 0, 0.035],
				[1931 * spot, 0.065, 0.18, 0, 0.035], [2874 * spot, 0.035, 0.12, 0, 0.035]]);
			return Math.tanh((body + top) * 1.3) * 0.8 + tail + ringing;
		};
	}, { seed: 200 + variant, peak: -1.2, fade: 0.15 });
	// Heard from away: the edge is gone, the boom and its echoes stay.
	render(`gun/sniper_remote_${variant + 1}`, 2, (next) => {
		const blast = band(700 * spot, 0.6), roll = low(800), soft = low(3400);
		return (t) => {
			const white = next();
			const body = thump(t, 110 * spot, 34, 0.24, 2.4) + blast(white) * env(t, 0.05, 0.001) * 1.6;
			const tail = roll(white, pole(250 + 900 * Math.exp(-t / 0.35))) * env(t, 0.55, 0.02, 0.02)
				* (1 + env(t, 0.09, 0.01, 0.24) + 0.7 * env(t, 0.12, 0.015, 0.55) + 0.5 * env(t, 0.15, 0.02, 0.98)) * 1.2;
			return soft(body + tail);
		};
	}, { seed: 210 + variant, peak: -1.5, fade: 0.25 });
});

// ─── Pistol ───────────────────────────────────────────────────────────────────

[0, 1, 2].forEach((variant) => {
	const spot = [1, 0.95, 1.05][variant];
	// Short and dry: snap, a small punch, the slide cycling.
	render(`gun/pistol_${variant + 1}`, 0.24, (next) => {
		const crack = high(1600), blast = band(1400 * spot, 0.7), snap = clack(0.045, 1.25 * spot, 0.2, 0.7);
		return (t) => {
			const white = next();
			return Math.tanh(1.4 * (thump(t, 240 * spot, 75, 0.035, 2.5) + crack(white) * env(t, 0.006, 0.0002) * 0.7
				+ blast(white) * env(t, 0.022) * 1.5)) * 0.8 + snap(t, white);
		};
	}, { seed: 220 + variant, peak: -1.2, fade: 0.03 });
	render(`gun/pistol_remote_${variant + 1}`, 0.5, (next) => {
		const blast = band(1100 * spot, 0.6), roll = low(1200), soft = low(3800);
		return (t) => {
			const white = next();
			return soft(thump(t, 180 * spot, 65, 0.05, 2) * 0.8 + blast(white) * env(t, 0.025, 0.001) * 1.5
				+ roll(white) * env(t, 0.09, 0.008, 0.03) * (1 + env(t, 0.04, 0.006, 0.14)) * 0.7);
		};
	}, { seed: 230 + variant, peak: -1.5, fade: 0.08 });
});

// ─── Knife ────────────────────────────────────────────────────────────────────

[0, 1, 2].forEach((variant) => {
	const spot = [1, 0.9, 1.1][variant];
	// The blade through air: a band of noise that climbs as the arm speeds up and falls away, over a low shove.
	render(`gun/knife_${variant + 1}`, 0.24, (next) => {
		const air = sweep(), body = low(500);
		return (t) => {
			const white = next(), swing = Math.exp(-(((t - 0.095 / spot) / 0.042) ** 2));
			return (air(white, (500 + 2400 * swing) * spot, 2.4) * 0.8 + body(white) * 1.2) * swing
				+ modes(t, [[3900 * spot, 0.012, 0.05, 0, 0.07]]);
		};
	}, { seed: 240 + variant, peak: -4, fade: 0.02 });
});

[0, 1].forEach((variant) => {
	const spot = [1, 1.06][variant];
	// On armour: the point bites a plate, which clangs.
	render(`gun/knife_armour_${variant + 1}`, 0.4, parts(
		weight(0, 190 * spot, 70, 0.04, 0.8), clack(0, 0.9 * spot, 0.9, 2),
		(t) => modes(t, [[1150 * spot, 0.3, 0.09], [2380 * spot, 0.22, 0.07], [3420 * spot, 0.1, 0.045]]),
		slide(0.012, 0.075, 3000, 0.35)), { seed: 250 + variant, peak: -2 });
	// On a wall: a dull stab, grit and a scrape.
	render(`gun/knife_wall_${variant + 1}`, 0.3, (next) => {
		const stab = low(1400), scrape = band(2100 * spot, 1.3);
		return (t) => {
			const white = next();
			return thump(t, 150 * spot, 60, 0.035, 2) * 0.7 + stab(white) * env(t, 0.018) * 1.8
				+ scrape(white) * run(t, 0.02, 0.17) * Math.exp(-t / 0.07) * (0.5 + 0.5 * Math.abs(Math.sin(190 * t))) * 0.9
				+ modes(t, [[2600 * spot, 0.12, 0.02]]);
		};
	}, { seed: 260 + variant, peak: -3 });
});

// ─── Reloads ──────────────────────────────────────────────────────────────────

const reload = (name, seconds, seed, ...list) => render("gun/" + name, seconds, parts(...list), { seed, peak: -2.5 });
// Sniper: a long heavy magazine and a two-stroke bolt.
reload("sniper_mag_out", 0.34, 270, clack(0, 0.8, 0.7), slide(0.03, 0.2, 1100, 0.5), clack(0.2, 0.55, 0.6), weight(0.2, 130, 60, 0.04, 0.5));
reload("sniper_mag_in", 0.36, 271, slide(0, 0.1, 1300, 0.45), clack(0.11, 0.65, 1), weight(0.11, 170, 55, 0.06, 1), clack(0.19, 1.1, 0.4));
reload("sniper_bolt_pull", 0.32, 272, clack(0, 1.15, 0.6), slide(0.04, 0.17, 1700, 0.7), clack(0.17, 0.7, 1, 1.8), weight(0.17, 140, 70, 0.03, 0.5));
reload("sniper_bolt_push", 0.32, 273, slide(0, 0.11, 1900, 0.7), clack(0.11, 0.75, 1, 1.6), weight(0.11, 160, 65, 0.04, 0.7), clack(0.18, 1.05, 0.7));
// Pistol: smaller parts, quicker.
reload("pistol_mag_out", 0.22, 274, clack(0, 1.35, 0.7, 0.7), slide(0.02, 0.11, 2300, 0.4), clack(0.11, 1, 0.3, 0.6));
reload("pistol_mag_in", 0.22, 275, slide(0, 0.05, 2100, 0.35), clack(0.055, 1.1, 1), weight(0.055, 220, 90, 0.025, 0.8));
reload("pistol_slide", 0.24, 276, slide(0, 0.07, 2600, 0.6), clack(0.07, 1.3, 0.8), clack(0.12, 1.15, 1), weight(0.12, 200, 90, 0.025, 0.5));

// ─── Switching: the old weapon into its holster ─────────────────────────────
// The draw that follows is the weapon's pieces, each at its moment: build_assembly.js. A holster is over before
// the first of them (the pistol's, 0.164 s into its draw), so the two never overlap.
const holster = (name, seconds, seed, ...list) => render("gun/switch_" + name, seconds, parts(...list), { seed, peak: -3 });
holster("rifle", 0.17, 280, slide(0, 0.09, 900, 0.5), clack(0.08, 0.75, 0.55), weight(0.08, 130, 65, 0.03, 0.5));
holster("sniper", 0.2, 281, slide(0, 0.11, 600, 0.6), clack(0.1, 0.5, 0.7, 2), weight(0.1, 110, 48, 0.05, 0.9));
holster("pistol", 0.12, 282, slide(0, 0.06, 1800, 0.4), clack(0.05, 1.25, 0.4, 0.6));
holster("knife", 0.14, 283, slide(0, 0.1, 700, 0.5), clack(0.1, 1.15, 0.25));

// ─── The sniper's casing: heavy brass bouncing twice ──────────────────────────

[0, 1].forEach((variant) => {
	const spot = [1, 1.07][variant];
	const bounce = (at, gain, pitch) => (t) => gain * (modes(t - at, [[1420 * spot * pitch, 0.5, 0.06], [2310 * spot * pitch, 0.4, 0.05],
		[3630 * spot * pitch, 0.2, 0.03]]) + thump(t - at, 420, 180, 0.012, 1.5) * 0.5);
	render(`gun/casing_${variant + 1}`, 0.42, parts(bounce(0, 1, 1), bounce(0.13 + variant * 0.015, 0.5, 1.03), bounce(0.215 + variant * 0.02, 0.22, 0.98)),
		{ seed: 290 + variant, peak: -5 });
});
