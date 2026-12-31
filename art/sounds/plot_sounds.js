// Draws the waveform and a log-frequency spectrogram of WAV files, to look at sounds without playing them.
// node art/sounds/plot_sounds.js [--width=640] [--columns=2] out.png a.wav b.wav ...
const fs = require("node:fs");
const zlib = require("node:zlib");

const args = process.argv.slice(2);
const option = (name, fallback) => Number((args.find(arg => arg.startsWith("--" + name + "=")) || "").split("=")[1] || fallback);
const COLUMNS = option("columns", 2), WIDTH = option("width", 640), WAVE = 44, SPECTRUM = 84, LABEL = 18, ROW = LABEL + WAVE + SPECTRUM + 8;
const [target, ...files] = args.filter(arg => !arg.startsWith("--"));
const LOW = 40, HIGH = 16000, FFT = 2048;
const rows = Math.ceil(files.length / COLUMNS);
const image = { width: COLUMNS * WIDTH, height: rows * ROW, data: Buffer.alloc(COLUMNS * WIDTH * rows * ROW * 3, 20) };

function pixel(x, y, r, g, b) {
	if (x < 0 || y < 0 || x >= image.width || y >= image.height) return;
	const at = (y * image.width + x) * 3;
	image.data[at] = r; image.data[at + 1] = g; image.data[at + 2] = b;
}

// 5 by 7 glyphs, a byte a row, the leftmost pixel in the top bit.
const FONT = {
	A: "0E11111F111111", B: "1E11111E11111E", C: "0E11101010110E", D: "1E11111111111E", E: "1F10101E10101F",
	F: "1F10101E101010", G: "0E11101013110F", H: "1111111F111111", I: "0E04040404040E", J: "0702020202120C",
	K: "11121418141211", L: "1010101010101F", M: "111B1515111111", N: "11191513111111", O: "0E11111111110E",
	P: "1E11111E101010", Q: "0E11111115120D", R: "1E11111E141211", S: "0F10100E01011E", T: "1F040404040404",
	U: "1111111111110E", V: "11111111110A04", W: "1111111515150A", X: "11110A040A1111", Y: "11110A04040404",
	Z: "1F01020408101F",
	"0": "0E11131519110E", "1": "040C040404040E", "2": "0E11010608101F", "3": "0E11010601110E", "4": "02060A121F0202",
	"5": "1F101E0101110E", "6": "0608101E11110E", "7": "1F010204080808", "8": "0E11110E11110E", "9": "0E11110F01020C",
	"_": "0000000000001F", "-": "0000001F000000", ".": "00000000000C0C", ":": "000C0C000C0C00", "/": "01010204081010",
	" ": "00000000000000", "+": "0004041F040400", "=": "0000001F00001F", "?": "0E110102000004"
};

function text(string, x, y, r, g, b) {
	for (const character of string.toUpperCase()) {
		const glyph = FONT[character] || FONT["?"] || FONT[" "];
		for (let row = 0; row < 7; row++) {
			const bits = parseInt(glyph.slice(row * 2, row * 2 + 2), 16);
			for (let column = 0; column < 5; column++) {
				if (bits & (1 << (4 - column))) pixel(x + column, y + row, r, g, b);
			}
		}
		x += 6;
	}
}

// Iterative radix-2 FFT on re/im arrays of FFT complex points, scaled so a full-scale sine reads 0 dB.
const twiddles = Array.from({ length: FFT / 2 }, (_, k) => [Math.cos(-2 * Math.PI * k / FFT), Math.sin(-2 * Math.PI * k / FFT)]);
function spectrum(samples, start) {
	const re = new Float64Array(FFT), im = new Float64Array(FFT);
	for (let i = 0; i < FFT; i++) re[i] = (samples[start + i] || 0) * (0.5 - 0.5 * Math.cos(2 * Math.PI * i / FFT));
	for (let length = 2; length <= FFT; length <<= 1) {
		const step = FFT / length, half = length >> 1;
		for (let block = 0; block < FFT; block += length) {
			for (let k = 0; k < half; k++) {
				const [c, s] = twiddles[k * step];
				const a = block + k, b = a + half;
				const xr = re[b] * c - im[b] * s, xi = re[b] * s + im[b] * c;
				re[b] = re[a] - xr; im[b] = im[a] - xi;
				re[a] += xr; im[a] += xi;
			}
		}
	}
	const out = new Float64Array(FFT / 2);
	for (let k = 0; k < FFT / 2; k++) out[k] = 20 * Math.log10(4 * Math.hypot(re[k], im[k]) / FFT + 1e-9);
	return out;
}

function read(file) {
	const buffer = fs.readFileSync(file);
	const channels = buffer.readUInt16LE(22), rate = buffer.readUInt32LE(24), bits = buffer.readUInt16LE(34);
	let at = 12;
	while (buffer.toString("ascii", at, at + 4) !== "data") at += 8 + buffer.readUInt32LE(at + 4);
	const start = at + 8, frames = buffer.readUInt32LE(at + 4) / (bits / 8) / channels;
	const x = new Float64Array(frames);
	for (let i = 0; i < frames; i++) {
		let sum = 0;
		for (let channel = 0; channel < channels; channel++) {
			const offset = start + (i * channels + channel) * (bits / 8);
			sum += bits === 16 ? buffer.readInt16LE(offset) / 32768 : buffer.readInt8(offset) / 128;
		}
		x[i] = sum / channels;
	}
	return { x, rate };
}

function colour(level) {
	// -84 dB deep blue to 0 dB near white, through orange.
	const t = Math.max(0, Math.min(1, (level + 84) / 84));
	const stops = [[0, 8, 20, 70], [0.4, 40, 110, 170], [0.7, 220, 150, 50], [1, 250, 245, 230]];
	for (let i = 1; i < stops.length; i++) {
		if (t <= stops[i][0]) {
			const u = (t - stops[i - 1][0]) / (stops[i][0] - stops[i - 1][0]);
			return [0, 1, 2].map(k => Math.round(stops[i - 1][k + 1] + u * (stops[i][k + 1] - stops[i - 1][k + 1])));
		}
	}
	return [250, 245, 230];
}

files.forEach((file, index) => {
	const column = index % COLUMNS, row = Math.floor(index / COLUMNS);
	const left = column * WIDTH, top = row * ROW;
	const { x, rate } = read(file);
	let peak = 0, energy = 0;
	for (const value of x) { peak = Math.max(peak, Math.abs(value)); energy += value * value; }
	const db = value => (20 * Math.log10(value + 1e-9)).toFixed(1);
	const name = file.replace(/\\/g, "/").split("/").slice(-2).join("/");
	text(`${name}  ${(x.length / rate * 1000).toFixed(0)}ms peak ${db(peak)} rms ${db(Math.sqrt(energy / x.length))} ${(rate / 1000)}k`,
		left + 2, top + 2, 210, 210, 210);

	// Waveform: the loudest and quietest sample of every pixel column.
	for (let px = 0; px < WIDTH; px++) {
		const from = Math.floor(px * x.length / WIDTH), to = Math.max(from + 1, Math.floor((px + 1) * x.length / WIDTH));
		let low = 1, high = -1;
		for (let i = from; i < to; i++) { low = Math.min(low, x[i]); high = Math.max(high, x[i]); }
		const middle = top + LABEL + WAVE / 2;
		for (let y = Math.round(middle - high * WAVE / 2); y <= Math.round(middle - low * WAVE / 2); y++) pixel(left + px, y, 120, 230, 120);
	}
	for (let px = 0; px < WIDTH; px++) pixel(left + px, top + LABEL + WAVE / 2, 40, 60, 40);

	// Spectrogram: the loudest bin of each log-spaced band.
	const frames = Math.min(WIDTH, Math.max(1, x.length - FFT));
	const hzPerBin = rate / FFT;
	for (let frame = 0; frame < frames; frame++) {
		const bins = spectrum(x, Math.floor(frame * (x.length - FFT) / frames));
		for (let y = 0; y < SPECTRUM; y++) {
			const high = HIGH * Math.pow(LOW / HIGH, y / SPECTRUM), low = HIGH * Math.pow(LOW / HIGH, (y + 1) / SPECTRUM);
			let level = -120;
			for (let k = Math.max(1, Math.floor(low / hzPerBin)); k <= Math.min(bins.length - 1, Math.ceil(high / hzPerBin)); k++) level = Math.max(level, bins[k]);
			const [r, g, b] = colour(level);
			for (let px = Math.floor(frame * WIDTH / frames); px < Math.floor((frame + 1) * WIDTH / frames); px++) pixel(left + px, top + LABEL + WAVE + y, r, g, b);
		}
	}
	// Time marks every 100 ms and the loop point of a loop, in the label row.
	for (let ms = 100; ms < x.length / rate * 1000; ms += 100) {
		const px = Math.round(ms / 1000 * rate / x.length * WIDTH);
		for (let y = top + LABEL + WAVE; y < top + LABEL + WAVE + 4; y++) pixel(left + px, y, 200, 200, 200);
	}
});

const { width, height, data } = image;
const raw = Buffer.alloc((width * 3 + 1) * height);
for (let y = 0; y < height; y++) {
	raw[y * (width * 3 + 1)] = 0;
	data.copy(raw, y * (width * 3 + 1) + 1, y * width * 3, (y + 1) * width * 3);
}
function chunk(type, body) {
	const length = Buffer.alloc(4); length.writeUInt32BE(body.length);
	const typed = Buffer.concat([Buffer.from(type), body]);
	const crc = Buffer.alloc(4); crc.writeUInt32BE(zlib.crc32(typed) >>> 0);
	return Buffer.concat([length, typed, crc]);
}
const header = Buffer.alloc(13);
header.writeUInt32BE(width, 0); header.writeUInt32BE(height, 4); header[8] = 8; header[9] = 2;
fs.writeFileSync(target, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", header),
	chunk("IDAT", zlib.deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]));
console.log(target, width + "x" + height, files.length, "files");
