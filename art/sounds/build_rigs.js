// Jetpack, climber and headshot sounds for game/audio. Everything is synthesized; no recordings.
// node art/sounds/build_rigs.js
const { rate, tau, random, pole, low, high, band, sweep, modes, thump, chirp, motor, grains, cyclic_noise, cyclic, render } = require("./synth.js");

// ─── Jetpack ──────────────────────────────────────────────────────────────────

// Ignite: the valve clicks twice, then the flame catches with a whoomph.
render("feedback/ignite", 0.42, (next) => {
	const gas = band(3600, 1.4), flame = low(200), ember = low(90);
	return (t) => {
		const white = next(), w = t - 0.03;
		const open = 220 + 1700 * (1 - Math.exp(-Math.max(w, 0) / 0.035)) * Math.exp(-Math.max(w, 0) / 0.11);
		const click = modes(t, [[3100, 0.5, 0.004], [5400, 0.25, 0.003], [1200, 0.3, 0.006],
			[2650, 0.32, 0.004, 0, 0.011], [4900, 0.16, 0.003, 0, 0.011]])
			+ gas(white) * (0.6 * Math.exp(-t / 0.006) + (t >= 0.011 ? 0.3 * Math.exp(-(t - 0.011) / 0.005) : 0));
		const lit = w < 0 ? 0 : thump(w - 0.012, 120, 44, 0.09, 2.2) * 0.8
			+ flame(white, pole(open)) * (1 - Math.exp(-w / 0.03)) * Math.exp(-w / 0.16) * 1.6
			+ ember(white) * (1 - Math.exp(-w / 0.05)) * Math.exp(-w / 0.2) * 2.5;
		return click * 0.8 + lit;
	};
}, { seed: 11 });

// A pitched body: a sine and its harmonics, driven a little so it growls.
const growl = (phase, drive = 1.8) => Math.tanh(drive * (Math.sin(phase) + 0.7 * Math.sin(2 * phase + 0.4)
	+ 0.5 * Math.sin(3 * phase + 1.1) + 0.3 * Math.sin(4 * phase + 2))) / Math.tanh(drive);

// Burn loop: a turbine thruster. A low blade-chopped roar, a power tone over it and a beating whine on top; the
// little air there is lies low-passed far under them. Every component repeats over the two seconds.
// The game moves its pitch and level with the body's speed (move_audio.gd).
render("feedback/hover", 2, (next) => {
	const white = cyclic_noise(2 * rate, next);
	const first = low(420), second = low(420);
	const air = cyclic(white, x => second(first(x)));
	return (t, i) => {
		const chop = Math.sin(tau * 27.5 * t), wobble = 0.6 * Math.sin(tau * 3.5 * t);
		return growl(tau * 55 * t) * (0.42 + 0.08 * chop)
			+ 0.16 * Math.sin(tau * 220 * t + 0.5) * (1 + 0.2 * chop) + 0.09 * Math.sin(tau * 330 * t + 1.7)
			+ 0.13 * Math.sin(tau * 740 * t + wobble) + 0.08 * Math.sin(tau * 743 * t + 2)
			+ 0.05 * Math.sin(tau * 1480 * t + 2 * wobble) + 0.018 * Math.sin(tau * 2221 * t + 0.3)
			+ air[i] * 0.05;
	};
}, { loop: true, peak: -2, seed: 12 });

// Afterburner loop: a hotter roar, pulsing at 11 Hz, over a growling combustion tone.
render("feedback/boost", 2, (next) => {
	const white = cyclic_noise(2 * rate, next);
	const rumble = cyclic(white, low(180)), roar = cyclic(white, band(760, 0.6)), heat = cyclic(white, band(2400, 0.5));
	const pulse = t => 0.5 + 0.5 * Math.sin(tau * 22 * t);
	return (t, i) => rumble[i] * (0.34 + 0.16 * pulse(t))
		+ roar[i] * (0.24 - 0.06 * pulse(t))
		+ heat[i] * 0.07
		+ 0.2 * Math.tanh(2.5 * Math.sin(tau * 93 * t)) / Math.tanh(2.5) * (0.6 + 0.4 * pulse(t))
		+ 0.14 * Math.sin(tau * 376 * t) + 0.07 * Math.sin(tau * 752 * t + 0.5) + 0.035 * Math.sin(tau * 1128 * t + 1.1)
		+ 0.035 * Math.sin(tau * 1904 * t + 0.9 * Math.sin(tau * 2.5 * t));
}, { loop: true, peak: -2, seed: 13 });

// Cut-out: the valve thumps shut and the turbine's tones drop away, over with the loop's fade.
render("jetpack/cutout", 0.3, (next) => {
	const wind = low(420);
	return (t) => {
		const drop = Math.exp(-t / 0.08);
		const turn = hz => tau * hz * (0.35 * t + 0.65 * 0.08 * (1 - drop)); // falls to 35% of hz
		const run = Math.exp(-t / 0.075) * (1 - Math.exp(-t / 0.008));
		return thump(t, 110, 48, 0.06, 2.4) * 0.8 + run * (0.3 * growl(turn(110)) + 0.2 * Math.sin(turn(740))
			+ 0.07 * Math.sin(turn(1480))) + wind(next()) * run * 0.2;
	};
}, { seed: 14, fade: 0.05 });

// Booster shift: the valve shuts, a servo slides the booster along the track, it locks and fires.
render("jetpack/shift", 0.44, (next) => {
	const slide = band(2000, 0.8), gas = band(3600, 1.4), flame = low(300);
	return (t) => {
		const white = next(), s = t - 0.02, w = t - 0.285;
		const shut = modes(t, [[2600, 0.4, 0.004], [5200, 0.2, 0.003]]) + gas(white) * 0.4 * Math.exp(-t / 0.006);
		const glide = slide(white) * 0.22, blast = flame(white, pole(300 + 1200 * (1 - Math.exp(-Math.max(w, 0) / 0.03)) * Math.exp(-Math.max(w, 0) / 0.09)));
		const servo = s < 0 || s > 0.24 ? 0 : (motor(s, 0.2, 170, 255) * (0.55 + 0.45 * (0.5 + 0.5 * Math.sin(tau * 47 * s))) * 0.7 + glide)
			* (1 - Math.exp(-s / 0.012)) * Math.min(1, (0.24 - s) / 0.03);
		const lock = modes(t, [[1180, 0.6, 0.02, 0, 0.24], [1890, 0.5, 0.016, 0, 0.24], [2740, 0.35, 0.012, 0, 0.24],
			[720, 0.4, 0.03, 0, 0.24], [190, 0.6, 0.035, -900, 0.24]]) * 1.1;
		const fire = w < 0 ? 0 : thump(w - 0.01, 110, 45, 0.07, 2.2) * 0.7
			+ blast * (1 - Math.exp(-w / 0.025)) * Math.exp(-w / 0.11) * 0.8;
		return shut + servo + lock + fire;
	};
}, { seed: 15 });

// Fuel empty: the burner coughs four times, each weaker than the last.
render("jetpack/sputter", 0.6, (next) => {
	const burner = band(700, 0.6), puff = low(500), gas = band(3600, 1.4);
	const coughs = [[0, 1], [0.085, 0.75], [0.2, 0.5], [0.34, 0.3]];
	return (t) => {
		const white = next(), hiss = gas(white), puffNoise = puff(white);
		let sample = burner(white) * Math.exp(-t / 0.18) * (1 - Math.exp(-t / 0.01)) * 0.35;
		for (const [at, gain] of coughs) {
			const c = t - at;
			if (c < -0.012) continue;
			sample += thump(c, 90, 40, 0.055, 2.4) * gain * 0.9 + hiss * gain * 0.35 * Math.exp(-(c + 0.012) / 0.005)
				+ modes(c + 0.012, [[3000, 0.3 * gain, 0.004], [5300, 0.15 * gain, 0.003]])
				+ (c < 0 ? 0 : puffNoise * (1 - Math.exp(-c / 0.008)) * Math.exp(-c / 0.05) * gain * 2);
		}
		return sample;
	};
}, { seed: 16 });

// Recharge complete: a relay ticks.
render("jetpack/recharge", 0.14, (next) => {
	const gas = band(3600, 1.4);
	return (t) => {
		const hiss = gas(next());
		return modes(t, [[3400, 0.5, 0.004], [5200, 0.22, 0.003], [1800, 0.25, 0.006],
			[2900, 0.3, 0.004, 0, 0.016], [4700, 0.12, 0.003, 0, 0.016], [170, 0.35, 0.022, -600, 0.016]])
			+ hiss * (0.4 * Math.exp(-t / 0.005) + (t >= 0.016 ? 0.25 * Math.exp(-(t - 0.016) / 0.004) : 0));
	};
}, { seed: 17, peak: -6 });

// Heavy landing: the hydraulics take the weight, the frame clanks, a servo settles.
render("jetpack/thud", 0.42, (next) => {
	const squash = low(500), pressure = band(2400, 0.7);
	return (t) => {
		const white = next();
		const hydraulics = squash(white, pole(380 + 720 * Math.exp(-t / 0.02))) * (1 - Math.exp(-t / 0.006)) * Math.exp(-t / 0.11) * 0.75;
		const hiss = pressure(white) * (1 - Math.exp(-t / 0.004)) * Math.exp(-t / 0.045) * 0.22;
		const frame = modes(t, [[210, 0.5, 0.07, -400], [640, 0.35, 0.045], [1180, 0.3, 0.03], [2350, 0.15, 0.02, 0, 0.004]]);
		const settle = (t < 0.17 || t > 0.27 ? 0 : motor(t, 0.09, 150, 190) * (1 - Math.exp(-(t - 0.17) / 0.02)) * Math.min(1, (0.27 - t) / 0.03) * 0.18)
			+ modes(t, [[2800, 0.3, 0.004, 0, 0.26], [5100, 0.12, 0.003, 0, 0.26]]);
		return thump(t, 92, 36, 0.12, 3) * 1.1 + hydraulics + hiss + frame * 0.8 + settle;
	};
}, { seed: 18 });

// Brake loop: a new direction is asked for and the engine sheds the old speed first. The same turbine under
// load: a chopped groan and a wavering whine, with no vent hiss. Repeats every second.
render("jetpack/brake_loop", 1, (next) => {
	const white = cyclic_noise(rate, next);
	const first = low(500), second = low(500);
	const air = cyclic(white, x => second(first(x)));
	return (t, i) => {
		const pulse = 0.5 + 0.5 * Math.sin(tau * 14 * t), wobble = 1.5 * Math.sin(tau * 7 * t);
		return growl(tau * 82 * t, 2.4) * (0.34 + 0.18 * pulse)
			+ 0.15 * Math.sin(tau * 466 * t + wobble) + 0.07 * Math.sin(tau * 932 * t + 2 * wobble)
			+ 0.04 * Math.sin(tau * 1398 * t + 1) + air[i] * 0.05;
	};
}, { loop: true, peak: -3, seed: 19 });

// A start refused for lack of fuel: the starter bites, the flame fails, and the engine coughs once, dry.
render("jetpack/cough", 0.3, (next) => {
	const burner = band(700, 0.6), gas = band(3600, 1.4), puff = low(500);
	return (t) => {
		const white = next(), b = t - 0.095;
		const bite = modes(t, [[2800, 0.5, 0.005], [5200, 0.2, 0.004], [190, 0.5, 0.03, -700]]) + gas(white) * 0.6 * Math.exp(-t / 0.006)
			+ burner(white) * (1 - Math.exp(-t / 0.004)) * Math.exp(-t / 0.03) * 0.9;
		const fail = b < 0 ? 0 : thump(b, 85, 38, 0.06, 2.6) * 0.8 + puff(white) * (1 - Math.exp(-b / 0.006)) * Math.exp(-b / 0.045) * 1.4
			+ modes(b, [[2200, 0.25, 0.004]]);
		return bite * 0.8 + fail;
	};
}, { seed: 20, peak: -4 });

// ─── Climber ──────────────────────────────────────────────────────────────────

// Claw strikes: the weight of the arm and the claw's own clack, coloured by the surface. Three spots per surface.
["brick", "concrete", "steel"].forEach((surface, s) => {
	for (let variant = 0; variant < 3; variant++) {
		const spot = [1, 0.955, 1.045][variant];
		render(`climber/claw_${surface}_${variant}`, 0.26, (next) => {
			const crack = low(1000), snap = band(2400, 0.9), dust = band(800, 0.7), grit = band(2200, 1.2);
			return (t) => {
				const white = next();
				const snapNoise = snap(white), crackNoise = crack(white);
				let sample = thump(t, 150 * spot, 52, surface === "steel" ? 0.045 : 0.06, 2.5)
					+ modes(t, [[340 * spot, 0.45, 0.035], [710 * spot, 0.3, 0.028], [1290 * spot, 0.22, 0.02], [2200 * spot, 0.12, 0.012]]);
				if (surface === "brick") {
					sample += crackNoise * Math.exp(-t / 0.02) * 0.9 + modes(t, [[175 * spot, 0.5, 0.04], [268 * spot, 0.35, 0.03]])
						+ grit(white) * grains(t, [0.03 + variant * 0.004, 0.055, 0.085 - variant * 0.006]) * 0.3;
				} else if (surface === "concrete") {
					sample += snapNoise * Math.exp(-t / 0.012) * 0.7 + crackNoise * Math.exp(-t / 0.03) * 0.4
						+ modes(t, [[520 * spot, 0.5, 0.03], [980 * spot, 0.35, 0.025], [1650 * spot, 0.2, 0.018]])
						+ dust(white) * Math.exp(-t / 0.05) * 0.3;
				} else {
					sample += modes(t, [[620 * spot, 0.55, 0.16], [1470 * spot, 0.45, 0.12], [2330 * spot, 0.35, 0.09],
						[3180 * spot, 0.22, 0.06], [4300 * spot, 0.1, 0.04]])
						+ snapNoise * Math.exp(-t / 0.006) * 0.5 + crackNoise * Math.exp(-t / 0.02) * 0.3;
				}
				return sample;
			};
		}, { seed: 100 + s * 10 + variant });
	}
});

// The short servo of an arm swinging to its next hold.
[[230, 330, 38], [215, 300, 43], [245, 355, 34]].forEach(([hz0, hz1, mesh], variant) => {
	render(`climber/servo_${variant}`, 0.16, (next) => {
		const whine = band(2700, 1.2);
		return (t) => {
			const hiss = whine(next());
			const run = t < 0.115 ? (1 - Math.exp(-t / 0.008)) * Math.min(1, (0.115 - t) / 0.035) : 0;
			return motor(t, 0.11, hz0, hz1) * run * (0.65 + 0.35 * (0.5 + 0.5 * Math.sin(tau * mesh * t))) * 0.8
				+ hiss * run * 0.3 + modes(t, [[2200, 0.3, 0.005, 0, 0.118], [3900, 0.15, 0.004, 0, 0.118]]);
		};
	}, { seed: 120 + variant, peak: -5 });
});

// Reach: the arms shoot out, a fast zip that ends in a hydraulic click.
render("climber/reach", 0.12, (next) => {
	const zip = sweep();
	return (t) => {
		const white = next(), u = Math.min(t / 0.108, 1);
		const slide = zip(white, 500 * 7.6 ** u, 2.2) * (1 - Math.exp(-t / 0.004)) * (1 - 0.7 * u);
		const ram = motor(t, 0.1, 280, 950, [1, 0.4]) * (t < 0.1 ? (1 - Math.exp(-t / 0.006)) * Math.min(1, (0.1 - t) / 0.02) : 0) * 0.5;
		return slide * 0.9 + ram + modes(t, [[3300, 0.4, 0.003, 0, 0.108], [6100, 0.2, 0.002, 0, 0.108]]);
	};
}, { seed: 130, peak: -3 });

// Snap-back: the arms miss, whip back and slam into their rests.
render("climber/snap_back", 0.32, (next) => {
	const zip = sweep();
	return (t) => {
		const white = next(), a = t - 0.11, b = t - 0.135;
		const retract = zip(white, 3200 * (600 / 3200) ** Math.min(t / 0.09, 1), 2) * (1 - Math.exp(-t / 0.003)) * Math.exp(-t / 0.06) * 0.8
			+ motor(t, 0.09, 900, 300, [1, 0.4]) * (t < 0.09 ? (1 - Math.exp(-t / 0.004)) * Math.min(1, (0.09 - t) / 0.02) : 0) * 0.45;
		const slam = a < 0 ? 0 : modes(a, [[980, 0.5, 0.03], [1720, 0.45, 0.025], [2610, 0.3, 0.018]]) + thump(a, 105, 45, 0.08, 2.5) * 0.8
			+ (b < 0 ? 0 : modes(b, [[1040, 0.4, 0.028], [1830, 0.35, 0.022], [2760, 0.22, 0.015]]) * 0.7);
		const spring = b < 0 ? 0 : (Math.sin(tau * 85 * b + 0.4 * Math.sin(tau * 12 * b)) + 0.3 * Math.sin(tau * 170 * b)) * Math.exp(-b / 0.09) * 0.5;
		return retract + slam + spring;
	};
}, { seed: 131 });

// Transfer hit: both claws strike a wall an instant apart, and the whole arms ring.
render("climber/transfer_hit", 0.5, (next) => {
	const smash = band(2000, 0.7);
	const claw = (u, spot, gain) => u < 0 ? 0 : gain * (thump(u, 125, 38, 0.1, 3)
		+ modes(u, [[340 * spot, 0.5, 0.09], [710 * spot, 0.4, 0.07], [1290 * spot, 0.35, 0.06], [2200 * spot, 0.25, 0.04]]));
	return (t) => {
		const white = next(), b = t - 0.013;
		const boing = b < 0 ? 0 : Math.tanh(2 * (Math.sin(tau * 105 * b + 0.25 * Math.sin(tau * 7 * b))
			+ 0.4 * Math.sin(tau * 210 * b + 0.1 * Math.sin(tau * 7 * b)) + 0.2 * Math.sin(tau * 315 * b))) / Math.tanh(2) * Math.exp(-b / 0.22) * 0.55;
		return claw(t, 1, 1) + claw(b, 1.06, 0.8) + boing + smash(white) * Math.exp(-t / 0.015) * 0.6;
	};
}, { seed: 132 });

// Pull loop: the motors strain under the body. Rises in pitch while it plays. Repeats every second.
render("climber/pull_loop", 1, (next) => {
	const white = cyclic_noise(rate, next);
	const strain = cyclic(white, band(900, 0.8)), grind = cyclic(white, low(300));
	return (t, i) => {
		const phase = tau * 96 * t + 0.04 * Math.sin(tau * 3 * t);
		const groan = Math.tanh(2.2 * (Math.sin(phase) + 0.5 * Math.sin(2 * phase + 0.3) + 0.3 * Math.sin(3 * phase + 1.0) + 0.15 * Math.sin(4 * phase))) / Math.tanh(2.2);
		return groan * (0.44 + 0.18 * (0.5 + 0.5 * Math.sin(tau * 16 * t))) + strain[i] * 0.22 + grind[i] * 0.2;
	};
}, { loop: true, peak: -3, seed: 133 });

// Settle: the body comes to rest on its new hold; something in the frame rattles.
render("climber/settle", 0.32, (next) => {
	const hiss = band(1900, 0.8);
	return (t) => {
		const white = next();
		let rattle = 0;
		for (const [at, gain] of [[0.012, 0.5], [0.034, 0.35], [0.062, 0.25], [0.1, 0.15]]) {
			if (t >= at) rattle += gain * modes(t - at, [[1500, 0.5, 0.008], [2500, 0.3, 0.006], [3600, 0.15, 0.004]]);
		}
		return thump(t, 110, 42, 0.09, 3) * 1.1 + hiss(white) * (1 - Math.exp(-t / 0.006)) * Math.exp(-t / 0.06) * 0.22
			+ rattle + modes(t, [[240, 0.4, 0.03, 0, 0.05], [380, 0.25, 0.025, 0, 0.05]]);
	};
}, { seed: 134 });

// Claw release: the valve clicks and the claws scrape off the wall.
render("climber/release", 0.2, (next) => {
	const scrape = band(2000, 0.6), gas = band(3600, 1.4);
	return (t) => {
		const white = next(), s = Math.max(t - 0.008, 0);
		const ratchet = 0.4 + 0.6 * Math.abs(Math.sin(tau * (40 * s + 60 * s * s)));
		return modes(t, [[2900, 0.4, 0.004], [5100, 0.2, 0.003]]) + gas(white) * 0.5 * Math.exp(-t / 0.005)
			+ (t < 0.008 ? 0 : scrape(white) * ratchet * (1 - Math.exp(-s / 0.01)) * Math.exp(-s / 0.06) * 0.6)
			+ chirp(t - 0.01, 420, 330, 0.03, 0.045, 0.35) + chirp(t - 0.01, 840, 660, 0.03, 0.03, 0.1);
	};
}, { seed: 135, peak: -5 });

// Corner: an arm re-plants, then the other, and the body swings onto the next face.
render("climber/corner", 0.36, (next) => {
	const tap = band(2400, 0.9), shift = low(500);
	return (t) => {
		const white = next(), a = t - 0.1, c = t - 0.19, snapNoise = tap(white);
		const arm = motor(t, 0.14, 200, 285) * (t < 0.14 ? (1 - Math.exp(-t / 0.01)) * Math.min(1, (0.14 - t) / 0.035) : 0) * 0.55;
		const plant = (u, gain) => u < 0 ? 0 : gain * (modes(u, [[520, 0.5, 0.02], [980, 0.3, 0.015]]) + snapNoise * Math.exp(-u / 0.012) * 0.5
			+ thump(u, 130, 60, 0.03, 2.2) * 0.4);
		const body = c < 0 ? 0 : thump(c, 88, 40, 0.08, 2.5) * 0.7 + shift(white) * (1 - Math.exp(-c / 0.01)) * Math.exp(-c / 0.05) * 0.35;
		return arm + plant(a, 1) + plant(c, 0.8) + body;
	};
}, { seed: 136 });

// Mantle: the motors heave the body over the edge, and it lands on the roof.
render("climber/mantle", 0.42, (next) => {
	const hiss = band(2200, 0.8);
	return (t) => {
		const white = next(), c = t - 0.25;
		const phase = tau * (78 * t + 68 * t * t); // 78 Hz rising to 112 Hz over the heave
		const strain = t > 0.26 ? 0 : Math.tanh(2.4 * (Math.sin(phase) + 0.5 * Math.sin(2 * phase + 0.3) + 0.3 * Math.sin(3 * phase + 1))) / Math.tanh(2.4)
			* (1 - Math.exp(-t / 0.03)) * Math.min(1, (0.26 - t) / 0.05) * (0.7 + 0.3 * (0.5 + 0.5 * Math.sin(tau * 16 * t))) * 0.6;
		const air = hiss(white) * (t > 0.26 ? 0 : (1 - Math.exp(-t / 0.03)) * Math.min(1, (0.26 - t) / 0.05)) * 0.2;
		const clunk = c < 0 ? 0 : thump(c, 100, 40, 0.1, 3) * 1.1 + modes(c, [[640, 0.45, 0.04], [1180, 0.35, 0.03], [2100, 0.2, 0.02]])
			+ (c < 0.02 || c > 0.12 ? 0 : motor(c, 0.1, 160, 210) * (1 - Math.exp(-(c - 0.02) / 0.02)) * Math.min(1, (0.12 - c) / 0.03) * 0.3);
		return strain + air + clunk;
	};
}, { seed: 137 });

// Wall jump: the claws let go and pneumatic rams kick the body off the wall.
render("feedback/leap", 0.26, (next) => {
	const kick = band(3000, 0.6), tail = low(1200);
	return (t) => {
		const white = next();
		const burst = kick(white) * (1 - Math.exp(-t / 0.002)) * Math.exp(-t / 0.035) * 1.3;
		const whoosh = tail(white, pole(300 + 900 * Math.exp(-t / 0.07))) * (1 - Math.exp(-t / 0.02)) * Math.exp(-t / 0.09) * 0.8;
		return burst + thump(t - 0.004, 130, 52, 0.09, 2.8) * 0.6 + whoosh + modes(t, [[2600, 0.3, 0.004], [4900, 0.12, 0.003]]);
	};
}, { seed: 138 });

// ─── Hit confirmation ─────────────────────────────────────────────────────────

// Headshot: a metal plate cracks, and the broken piece rings briefly. A body hit is only a tick.
render("feedback/headshot", 0.38, (next) => {
	const snap = high(1500);
	return (t) => {
		const r = Math.max(t - 0.008, 0);
		const crack = snap(next()) * Math.exp(-t / 0.0035) * 0.9
			+ chirp(t, 2100, 1500, 0.012, 0.014, 0.55) + chirp(t, 3400, 2500, 0.01, 0.01, 0.35)
			+ modes(t, [[900, 0.4, 0.02], [1350, 0.25, 0.015]]) + thump(t, 230, 90, 0.035, 2) * 0.5;
		const ring = (1 - Math.exp(-r / 0.008)) * modes(r, [[1890, 0.55, 0.13, -47], [2740, 0.42, 0.1, -68], [3510, 0.3, 0.08, -88], [4880, 0.18, 0.055, -122]]);
		return crack + ring * 0.9;
	};
}, { seed: 139, peak: -1, fade: 0.03 });
