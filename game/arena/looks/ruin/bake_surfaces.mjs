import { writeFileSync } from "node:fs";
import { deflateSync, crc32 } from "node:zlib";

// The tileable cloud field for overcast.gdshader. All other ruin textures come from bake.gd.
const size = 512;
const mix = (a, b, t) => a + (b - a) * t;
const clamp = (x, lo, hi) => Math.min(hi, Math.max(lo, x));
function hash(x, y, seed = 0) {
	let n = Math.imul(x + seed * 113, 0x45d9f3b) ^ Math.imul(y, 0x27d4eb2d);
	n = Math.imul(n ^ (n >>> 16), 0x45d9f3b);
	return ((n ^ (n >>> 16)) >>> 0) / 4294967295;
}
function noise(u, v, columns, rows, seed = 0) {
	const x = u * columns;
	const y = v * rows;
	const ix = Math.floor(x);
	const iy = Math.floor(y);
	const wrap = (n, count) => (n % count + count) % count;
	const sample = (i, j) => hash(wrap(i, columns), wrap(j, rows), seed);
	const smooth = t => t * t * (3 - 2 * t);
	const a = smooth(x - ix);
	const b = smooth(y - iy);
	return mix(mix(sample(ix, iy), sample(ix + 1, iy), a),
		mix(sample(ix, iy + 1), sample(ix + 1, iy + 1), a), b);
}
function chunk(name, bytes) {
	const type = Buffer.from(name);
	const result = Buffer.alloc(bytes.length + 12);
	result.writeUInt32BE(bytes.length);
	type.copy(result, 4);
	bytes.copy(result, 8);
	result.writeUInt32BE(crc32(result.subarray(4, -4)), result.length - 4);
	return result;
}
function bake(name, width, height, shade) {
	const header = Buffer.alloc(13);
	header.writeUInt32BE(width, 0);
	header.writeUInt32BE(height, 4);
	header[8] = 8;
	header[9] = 2;
	const pixels = Buffer.alloc(height * (width * 3 + 1));
	for (let y = 0; y < height; ++y) {
		for (let x = 0; x < width; ++x) {
			const rgb = shade((x + 0.5) / width, (y + 0.5) / height, x, y);
			const start = y * (width * 3 + 1) + x * 3 + 1;
			for (let c = 0; c < 3; ++c) pixels[start + c] = clamp(rgb[c], 0, 255);
		}
	}
	writeFileSync(new URL(name + ".png", import.meta.url), Buffer.concat([
		Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
		chunk("IHDR", header), chunk("IDAT", deflateSync(pixels)), chunk("IEND", Buffer.alloc(0)),
	]));
}

bake("cloud", size, size, (u, v) => {
	const cloud = noise(u, v, 4, 5, 21) * 0.47
		+ noise(u, v, 10, 12, 22) * 0.28
		+ noise(u, v, 23, 26, 23) * 0.15
		+ noise(u, v, 49, 57, 24) * 0.07
		+ noise(u, v, 101, 117, 25) * 0.03;
	const field = noise(u, v, 18, 21, 26) + (noise(u, v, 49, 52, 27) - 0.5) * 0.13;
	const cracks = (1 - clamp(Math.abs(field - 0.49) * 132, 0, 1)) *
		clamp((noise(u, v, 8, 8, 28) - 0.39) * 4, 0, 1);
	return [cloud * 255, cracks * 255, cloud * 255];
});
