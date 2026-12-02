#!/usr/bin/env node
/**
 * Generates the monster / prop sound effects Heavy Knight RPG was missing.
 *
 * Everything is synthesised from scratch (no samples, no numpy, no ffmpeg),
 * so it runs with the Bun that ships with the project tooling:
 *
 *     bun tools/generate_mob_sfx.js
 *
 * Output (assets/audio/sfx/):
 *   enemy_attack.wav     generic enemy swing/grunt (all mobs)
 *   monster_defeat.wav   heavy body fall + dust
 *   mob_hurt.wav         short wet hit reaction
 *   ghoul_death.wav      dry rattle + collapse (Hollowmere ghouls)
 *   knight_death.wav     plate-metal clatter (Playbox tin knights, arena)
 *   wolf_hurt.wav        beast yelp (Shadow Wolf)
 *   shield_impact.wav    Guard / Perfect Guard block
 *   rampart.wav          Rampart passive: golden bell + shimmer
 *   reflect.wav          reflected-damage ping
 *   item_pickup.wav      two-note loot chime
 *   bush_rustle.wav      ambush bush
 *   raana_appear.wav     monster summon / portal arrival
 *   chest_open.wav       wooden creak + latch
 *   door_open.wav        heavy door grind + thud
 *   goblin_attack/hurt/death.wav      chatter, squeal, shrill dying shriek
 *   orc_attack/hurt/death.wav         deep roar, grunt, dying bellow
 *   warchief_attack/hurt/death.wav    war horn, enraged bellow, long dying roar
 *   ghoul_attack/hurt.wav             dry rasping claw, hollow rattle
 *   ghoulhead_attack/hurt/death.wav   the Hollowmere raid boss Ghoul Head
 *   abyssal_attack/hurt/death/roar.wav  the Death Knight: spectral scream,
 *                                     hollow groan, choir of the damned
 *
 * The script reads every file back and prints its format, so a bad header is
 * caught before the project ever imports it.
 */
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SR = 44100;
const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const OUT_DIR = join(ROOT, "assets", "audio", "sfx");
mkdirSync(OUT_DIR, { recursive: true });

// ---------------------------------------------------------------------------
// DSP helpers
// ---------------------------------------------------------------------------

/** Deterministic noise source so regenerating never changes the sound. */
function noiseSource(seed) {
	let s = seed >>> 0;
	return () => {
		s = (s * 1664525 + 1013904223) >>> 0;
		return (s / 4294967296) * 2 - 1;
	};
}

function makeBuffer(seconds) {
	return new Float32Array(Math.ceil(seconds * SR));
}

function addInto(dst, startSec, src, gain = 1) {
	const start = Math.max(0, Math.round(startSec * SR));
	const end = Math.min(dst.length, start + src.length);
	for (let i = start; i < end; i++) dst[i] += src[i - start] * gain;
}

/** A quick fade-in/fade-out so nothing starts or ends on a click. */
function soften(sig, attack = 0.004, release = 0.02) {
	const a = Math.max(1, Math.round(attack * SR));
	const r = Math.max(1, Math.round(release * SR));
	for (let i = 0; i < Math.min(a, sig.length); i++) sig[i] *= i / a;
	for (let i = 0; i < Math.min(r, sig.length); i++) {
		const idx = sig.length - 1 - i;
		sig[idx] *= i / r;
	}
	return sig;
}

function lowpass(sig, cutoff) {
	const out = new Float32Array(sig.length);
	const a = 1 - Math.exp((-2 * Math.PI * cutoff) / SR);
	let y = 0;
	for (let i = 0; i < sig.length; i++) {
		y += a * (sig[i] - y);
		out[i] = y;
	}
	return out;
}

function highpass(sig, cutoff) {
	const lp = lowpass(sig, cutoff);
	const out = new Float32Array(sig.length);
	for (let i = 0; i < sig.length; i++) out[i] = sig[i] - lp[i];
	return out;
}

/** One decaying sine partial, the building block of every clank and chime. */
function partial(freq, seconds, decay, amp = 1, ratio = 1, delay = 0) {
	const n = Math.ceil(seconds * SR);
	const sig = new Float32Array(n);
	const start = Math.round(delay * SR);
	for (let i = start; i < n; i++) {
		const t = (i - start) / SR;
		sig[i] = Math.sin(2 * Math.PI * freq * ratio * t) * Math.exp(-t * decay) * amp;
	}
	return sig;
}

/** A sine that glides between two frequencies; the basis of every thump. */
function glide(f0, f1, seconds, decay, amp = 1) {
	const n = Math.ceil(seconds * SR);
	const sig = new Float32Array(n);
	let phase = 0;
	for (let i = 0; i < n; i++) {
		const t = i / SR;
		const p = Math.min(1, t / seconds);
		const f = f0 + (f1 - f0) * p;
		phase += (2 * Math.PI * f) / SR;
		sig[i] = Math.sin(phase) * Math.exp(-t * decay) * amp;
	}
	return sig;
}

/** Band-limited noise burst. */
function noiseBurst(seconds, seed, cutoff, decay, amp = 1) {
	const n = Math.ceil(seconds * SR);
	const rnd = noiseSource(seed);
	const raw = new Float32Array(n);
	for (let i = 0; i < n; i++) raw[i] = rnd();
	const shaped = lowpass(raw, cutoff);
	for (let i = 0; i < n; i++) shaped[i] *= Math.exp(-(i / SR) * decay) * amp;
	return shaped;
}

/** Cheap feedback echo; enough space for a metal impact without a reverb IR. */
function echo(sig, delaySec = 0.09, feedback = 0.3, mix = 0.25) {
	const out = sig.slice();
	const d = Math.round(delaySec * SR);
	for (let i = d; i < out.length; i++) out[i] += out[i - d] * feedback * mix;
	return out;
}

function mix(...layers) {
	const longest = Math.max(...layers.map((l) => l.length));
	const out = new Float32Array(longest);
	for (const layer of layers) {
		for (let i = 0; i < layer.length; i++) out[i] += layer[i];
	}
	return out;
}

function normalize(sig, peak = 0.85) {
	let max = 0;
	for (let i = 0; i < sig.length; i++) max = Math.max(max, Math.abs(sig[i]));
	const gain = max > 1e-6 ? peak / max : 0;
	for (let i = 0; i < sig.length; i++) sig[i] = Math.tanh(sig[i] * gain * 1.1);
	return sig;
}

// ---------------------------------------------------------------------------
// WAV writer (16-bit PCM, mono, 44.1 kHz)
// ---------------------------------------------------------------------------

function writeWav(name, sig, peak = 0.85) {
	const samples = normalize(sig, peak);
	const data = Buffer.alloc(44 + samples.length * 2);
	data.write("RIFF", 0, "ascii");
	data.writeUInt32LE(36 + samples.length * 2, 4);
	data.write("WAVE", 8, "ascii");
	data.write("fmt ", 12, "ascii");
	data.writeUInt32LE(16, 16);          // PCM chunk size
	data.writeUInt16LE(1, 20);           // format = PCM
	data.writeUInt16LE(1, 22);           // channels = mono
	data.writeUInt32LE(SR, 24);
	data.writeUInt32LE(SR * 2, 28);      // byte rate
	data.writeUInt16LE(2, 32);           // block align
	data.writeUInt16LE(16, 34);          // bits per sample
	data.write("data", 36, "ascii");
	data.writeUInt32LE(samples.length * 2, 40);
	for (let i = 0; i < samples.length; i++) {
		const v = Math.max(-1, Math.min(1, samples[i]));
		data.writeInt16LE(Math.round(v * 32767), 44 + i * 2);
	}
	const path = join(OUT_DIR, name);
	writeFileSync(path, data);
	return path;
}

function describe(path) {
	const buf = readFileSync(path);
	const channels = buf.readUInt16LE(22);
	const rate = buf.readUInt32LE(24);
	const bits = buf.readUInt16LE(34);
	const bytes = buf.readUInt32LE(40);
	const seconds = bytes / (rate * channels * (bits / 8));
	if (buf.toString("ascii", 0, 4) !== "RIFF" || buf.toString("ascii", 8, 12) !== "WAVE") {
		throw new Error(`bad WAV header: ${path}`);
	}
	return `${rate} Hz / ${channels} ch / ${bits} bit / ${seconds.toFixed(2)} s`;
}

// ---------------------------------------------------------------------------
// Enemy sounds
// ---------------------------------------------------------------------------

function enemyAttack() {
	const whoosh = noiseBurst(0.3, 21, 2600, 14, 0.55);
	const air = highpass(whoosh, 500);
	const growl = (() => {
		const n = Math.ceil(0.26 * SR);
		const sig = new Float32Array(n);
		const rnd = noiseSource(77);
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const f = 128 - 40 * Math.min(1, t / 0.26);
			const saw = 2 * ((t * f) % 1) - 1;
			sig[i] = (saw * 0.7 + rnd() * 0.3) * Math.exp(-t * 11);
		}
		return lowpass(sig, 720);
	})();
	const thump = glide(95, 52, 0.3, 12, 0.8);
	const out = mix(air, growl, thump);
	soften(out, 0.003, 0.06);
	return out;
}

function monsterDefeat() {
	const drop = glide(112, 38, 0.9, 3.2, 1.0);
	const dust = lowpass(noiseBurst(0.7, 5, 900, 5, 0.7), 1100);
	const clicks = new Float32Array(Math.ceil(0.9 * SR));
	for (let k = 0; k < 4; k++) {
		const click = highpass(noiseBurst(0.05, 30 + k, 3000, 40, 0.5), 900);
		addInto(clicks, 0.08 + k * 0.07, click);
	}
	const out = mix(drop, dust, clicks);
	soften(out, 0.003, 0.08);
	return out;
}

function mobHurt() {
	const body = glide(190, 95, 0.28, 18, 0.9);
	const grit = lowpass(noiseBurst(0.16, 13, 1400, 26, 0.55), 1800);
	const out = mix(body, grit);
	soften(out, 0.002, 0.04);
	return out;
}

function ghoulDeath() {
	const groan = (() => {
		const n = Math.ceil(0.85 * SR);
		const sig = new Float32Array(n);
		const rnd = noiseSource(41);
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const f = 150 - 55 * Math.min(1, t / 0.85);
			const saw = 2 * ((t * f) % 1) - 1;
			const trem = 0.6 + 0.4 * Math.sin(2 * Math.PI * 7 * t);
			sig[i] = (saw * 0.8 + rnd() * 0.2) * trem * Math.exp(-t * 2.4) * 0.8;
		}
		return lowpass(sig, 640);
	})();
	const rattle = new Float32Array(Math.ceil(0.9 * SR));
	for (let k = 0; k < 8; k++) {
		const at = 0.04 + k * 0.055 + (k % 3) * 0.012;
		addInto(rattle, at, highpass(noiseBurst(0.03, 60 + k, 2800, 60, 0.45), 1100));
	}
	const collapse = glide(84, 34, 0.45, 9, 0.9);
	const placed = new Float32Array(Math.ceil(0.95 * SR));
	addInto(placed, 0.55, collapse);
	const out = mix(groan, rattle, placed);
	soften(out, 0.004, 0.09);
	return out;
}

function knightDeath() {
	const out = new Float32Array(Math.ceil(1.0 * SR));
	const clank = (at, base, seed) => {
		const metal = mix(
			partial(base, 0.5, 12, 0.7, 1),
			partial(base, 0.4, 16, 0.45, 1.51),
			partial(base, 0.3, 22, 0.3, 2.36),
			partial(base, 0.2, 30, 0.2, 3.8),
			lowpass(noiseBurst(0.06, seed, 4200, 50, 0.4), 5200),
		);
		addInto(out, at, metal, 0.9);
	};
	clank(0.0, 760, 91);
	clank(0.13, 610, 92);
	clank(0.27, 880, 93);
	clank(0.44, 520, 94);
	const fall = glide(96, 32, 0.5, 7, 0.9);
	addInto(out, 0.62, fall);
	const outEcho = echo(out, 0.11, 0.28, 0.3);
	soften(outEcho, 0.003, 0.1);
	return outEcho;
}

function wolfHurt() {
	const n = Math.ceil(0.4 * SR);
	const sig = new Float32Array(n);
	let phase = 0;
	for (let i = 0; i < n; i++) {
		const t = i / SR;
		const p = Math.min(1, t / 0.4);
		const f = 860 - 340 * p;
		const vib = 1 + 0.02 * Math.sin(2 * Math.PI * 26 * t);
		phase += (2 * Math.PI * f * vib) / SR;
		sig[i] = (Math.sin(phase) + 0.35 * Math.sin(phase * 2)) * Math.exp(-t * 8);
	}
	const breath = highpass(noiseBurst(0.32, 71, 2400, 10, 0.25), 600);
	const out = mix(sig, breath);
	soften(out, 0.004, 0.07);
	return out;
}

// ---------------------------------------------------------------------------
// Combat feedback
// ---------------------------------------------------------------------------

function shieldImpact() {
	const out = new Float32Array(Math.ceil(0.62 * SR));
	const freqs = [
		[430, 0.55, 8],
		[690, 0.45, 10],
		[1040, 0.32, 13],
		[1560, 0.2, 17],
		[2380, 0.12, 22],
	];
	for (const [f, a, d] of freqs) {
		addInto(out, 0, partial(f, 0.6, d, a));
	}
	addInto(out, 0.0, lowpass(noiseBurst(0.05, 17, 5200, 70, 0.7), 6000));
	addInto(out, 0.0, glide(135, 68, 0.22, 16, 0.7));
	const wet = echo(out, 0.075, 0.22, 0.22);
	soften(wet, 0.002, 0.08);
	return wet;
}

function rampart() {
	const out = new Float32Array(Math.ceil(1.45 * SR));
	const bellFreqs = [
		[300, 1.0, 1.4],
		[603, 0.5, 1.9],
		[828, 0.35, 2.4],
		[1221, 0.22, 3.1],
		[1620, 0.12, 4.0],
	];
	for (const [f, a, d] of bellFreqs) {
		addInto(out, 0, partial(f, 1.4, d, a));
	}
	const penta = [659.3, 739.9, 880.0, 987.8, 1318.5, 1479.9, 1760.0];
	penta.forEach((f, k) => {
		const chime = mix(partial(f, 0.8, 7, 0.22), partial(f * 2, 0.5, 11, 0.09));
		addInto(out, 0.05 + k * 0.055, chime);
	});
	addInto(out, 0, glide(62, 46, 0.5, 10, 0.55));
	const wet = echo(echo(out, 0.13, 0.32, 0.35), 0.21, 0.2, 0.2);
	soften(wet, 0.004, 0.15);
	return wet;
}

function reflect() {
	const out = new Float32Array(Math.ceil(0.8 * SR));
	for (const [f, a, d] of [[1420, 0.55, 9], [2140, 0.35, 12], [3180, 0.2, 16]]) {
		addInto(out, 0, partial(f, 0.7, d, a));
	}
	const blip = (() => {
		const n = Math.ceil(0.22 * SR);
		const sig = new Float32Array(n);
		let phase = 0;
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const f = 900 + 900 * Math.min(1, t / 0.22);
			phase += (2 * Math.PI * f) / SR;
			sig[i] = Math.sin(phase) * Math.exp(-t * 14) * 0.35;
		}
		return sig;
	})();
	addInto(out, 0.04, blip);
	const wet = echo(out, 0.07, 0.25, 0.3);
	soften(wet, 0.002, 0.08);
	return wet;
}

function itemPickup() {
	const out = new Float32Array(Math.ceil(0.5 * SR));
	const note = (f, at, amp) => {
		const chime = mix(
			partial(f, 0.45, 9, amp),
			partial(f, 0.3, 14, amp * 0.4, 2),
			partial(f, 0.2, 20, amp * 0.15, 3),
		);
		addInto(out, at, chime);
	};
	note(1318.5, 0.0, 0.8);   // E6
	note(1975.5, 0.09, 0.65); // B6
	const air = highpass(noiseBurst(0.08, 8, 5000, 40, 0.15), 2500);
	addInto(out, 0.02, air);
	soften(out, 0.002, 0.06);
	return out;
}

// ---------------------------------------------------------------------------
// World sounds
// ---------------------------------------------------------------------------

function bushRustle() {
	const out = new Float32Array(Math.ceil(0.6 * SR));
	const grains = [[0.0, 0.55], [0.13, 0.4], [0.3, 0.3], [0.42, 0.2]];
	grains.forEach(([at, gain], k) => {
		const grain = highpass(noiseBurst(0.16, 100 + k, 3800, 16, gain), 420);
		addInto(out, at, grain);
	});
	soften(out, 0.006, 0.1);
	return out;
}

function raanaAppear() {
	const out = new Float32Array(Math.ceil(1.35 * SR));
	const swell = (() => {
		const n = Math.ceil(1.1 * SR);
		const sig = new Float32Array(n);
		const rnd = noiseSource(55);
		const lp = lowpass(new Float32Array(n).map(() => rnd()), 1200);
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const env = Math.min(1, t / 0.55) ** 2 * Math.exp(-Math.max(0, t - 0.55) * 3);
			sig[i] = lp[i] * env * 0.6;
		}
		return sig;
	})();
	addInto(out, 0, swell);
	addInto(out, 0.25, glide(58, 84, 0.8, 3, 0.6));
	const puff = lowpass(noiseBurst(0.25, 66, 1800, 12, 0.55), 2400);
	addInto(out, 0.48, puff);
	[987.8, 1318.5, 1760.0].forEach((f, k) => {
		addInto(out, 0.5 + k * 0.1, mix(partial(f, 0.7, 6, 0.2), partial(f * 2, 0.4, 10, 0.08)));
	});
	const wet = echo(out, 0.14, 0.33, 0.35);
	soften(wet, 0.01, 0.16);
	return wet;
}

function chestOpen() {
	const out = new Float32Array(Math.ceil(0.8 * SR));
	const creak = (() => {
		const n = Math.ceil(0.55 * SR);
		const sig = new Float32Array(n);
		const rnd = noiseSource(120);
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const stick = Math.sin(2 * Math.PI * (26 + 8 * Math.sin(2 * Math.PI * 3 * t)) * t);
			const env = Math.min(1, t / 0.05) * Math.exp(-Math.max(0, t - 0.12) * 5);
			sig[i] = (rnd() * 0.7 + stick * 0.3) * env * 0.5;
		}
		return highpass(lowpass(sig, 1500), 200);
	})();
	addInto(out, 0.06, creak);
	addInto(out, 0.0, highpass(noiseBurst(0.05, 121, 4200, 55, 0.5), 900));
	addInto(out, 0.52, glide(120, 62, 0.24, 14, 0.55));
	soften(out, 0.003, 0.09);
	return out;
}

function doorOpen() {
	const out = new Float32Array(Math.ceil(0.95 * SR));
	const grind = (() => {
		const n = Math.ceil(0.7 * SR);
		const sig = new Float32Array(n);
		const rnd = noiseSource(140);
		for (let i = 0; i < n; i++) {
			const t = i / SR;
			const lfo = 0.6 + 0.4 * Math.sin(2 * Math.PI * 7 * t);
			const env = Math.min(1, t / 0.08) * Math.exp(-Math.max(0, t - 0.3) * 4);
			sig[i] = rnd() * lfo * env * 0.8;
		}
		return highpass(lowpass(sig, 420), 60);
	})();
	addInto(out, 0, grind);
	addInto(out, 0.58, glide(92, 40, 0.34, 9, 0.85));
	const wet = echo(out, 0.16, 0.2, 0.2);
	soften(wet, 0.006, 0.12);
	return wet;
}

// ---------------------------------------------------------------------------
// Species voices
// ---------------------------------------------------------------------------

/** Soft-clipping drive: the grit that makes growls and screams bite. */
function drive(sig, amount = 2.0) {
	const out = new Float32Array(sig.length);
	for (let i = 0; i < sig.length; i++) out[i] = Math.tanh(sig[i] * amount);
	return out;
}

/** A voiced growl/scream: driven saw plus grit, gliding from f0 to f1. */
function voice(f0, f1, seconds, opts = {}) {
	const { seed = 9, decay = 5, cutoff = 900, grit = 0.25, trem = 0, driveAmt = 2.2,
		attack = 0.012, shape = 1 } = opts;
	const n = Math.ceil(seconds * SR);
	const sig = new Float32Array(n);
	const rnd = noiseSource(seed);
	let phase = 0;
	for (let i = 0; i < n; i++) {
		const t = i / SR;
		const p = Math.min(1, t / seconds);
		const f = f0 + (f1 - f0) * Math.pow(p, shape);
		const wob = 1 + 0.015 * Math.sin(2 * Math.PI * 5.5 * t)
			+ (trem > 0 ? 0.4 * trem * Math.sin(2 * Math.PI * trem * t) : 0);
		phase += (2 * Math.PI * f * wob) / SR;
		const saw = 2 * ((phase / (2 * Math.PI)) % 1) - 1;
		const env = Math.min(1, t / Math.max(attack, 0.001)) * Math.exp(-t * decay);
		sig[i] = (saw * (1 - grit) + rnd() * grit) * env;
	}
	return drive(lowpass(sig, cutoff), driveAmt);
}

/** Dry bone rattle: a handful of tiny filtered clicks. */
function rattle(seconds, count, seed, gain = 0.4) {
	const out = new Float32Array(Math.ceil(seconds * SR));
	for (let k = 0; k < count; k++) {
		const at = 0.03 + k * (seconds / (count + 2)) + (k % 3) * 0.011;
		addInto(out, at, highpass(noiseBurst(0.03, seed + k, 2900, 60, gain), 1100));
	}
	return out;
}


// --- Goblins: small, quick and screechy -----------------------------------

function goblinAttack() {
	const chatter = voice(470, 280, 0.2, { seed: 211, decay: 15, cutoff: 2800, grit: 0.34, trem: 34, driveAmt: 2.8 });
	const snarl = voice(190, 105, 0.32, { seed: 212, decay: 8, cutoff: 950, grit: 0.42, driveAmt: 3.2 });
	const swipe = highpass(noiseBurst(0.24, 213, 4600, 24, 0.5), 1100);
	const out = mix(chatter, snarl, swipe);
	soften(out, 0.003, 0.06);
	return out;
}

function goblinHurt() {
	const yelp = voice(820, 380, 0.26, { seed: 221, decay: 11, cutoff: 3400, grit: 0.28, driveAmt: 2.4 });
	const gas = highpass(noiseBurst(0.14, 222, 3200, 30, 0.3), 1200);
	const out = mix(yelp, gas);
	soften(out, 0.002, 0.05);
	return out;
}

function goblinDeath() {
	const out = new Float32Array(Math.ceil(0.95 * SR));
	addInto(out, 0, voice(640, 150, 0.7, { seed: 231, decay: 3.6, cutoff: 3000, grit: 0.36, trem: 9, driveAmt: 3 }));
	addInto(out, 0.2, rattle(0.5, 6, 240, 0.35));
	addInto(out, 0.5, glide(96, 40, 0.4, 8, 0.7));
	const wet = echo(out, 0.11, 0.2, 0.18);
	soften(wet, 0.004, 0.1);
	return wet;
}


// --- Orcs: heavy, guttural, armed ------------------------------------------

function orcAttack() {
	const roar = voice(126, 88, 0.42, { seed: 311, decay: 4.6, cutoff: 820, grit: 0.44, trem: 15, driveAmt: 3.6 });
	const swing = lowpass(noiseBurst(0.3, 312, 1800, 16, 0.6), 2200);
	const thump = glide(88, 44, 0.32, 12, 0.8);
	const out = mix(roar, swing, thump);
	soften(out, 0.003, 0.07);
	return out;
}

function orcHurt() {
	const grunt = voice(200, 96, 0.32, { seed: 321, decay: 9, cutoff: 950, grit: 0.4, driveAmt: 3.2 });
	const hit = lowpass(noiseBurst(0.1, 322, 1500, 40, 0.4), 2000);
	const out = mix(grunt, hit);
	soften(out, 0.002, 0.05);
	return out;
}

function orcDeath() {
	const out = new Float32Array(Math.ceil(1.25 * SR));
	addInto(out, 0, voice(150, 46, 1.05, { seed: 331, decay: 2.4, cutoff: 760, grit: 0.46, trem: 7, driveAmt: 3.6 }));
	addInto(out, 0.55, glide(92, 34, 0.7, 5, 1.0));
	addInto(out, 0.6, lowpass(noiseBurst(0.6, 332, 900, 5, 0.6), 1200));
	const wet = echo(out, 0.13, 0.22, 0.2);
	soften(wet, 0.004, 0.1);
	return wet;
}


// --- Orc Warchief (elite boss): war horn and a bigger chest -----------------

function warchiefAttack() {
	const horn = mix(
		voice(146, 116, 0.75, { seed: 411, decay: 2.6, cutoff: 1500, grit: 0.3, trem: 6, driveAmt: 3.4 }),
		voice(219, 174, 0.7, { seed: 412, decay: 3.0, cutoff: 1800, grit: 0.26, driveAmt: 3.0 }),
	);
	const swing = lowpass(noiseBurst(0.42, 413, 1500, 11, 0.7), 2000);
	const sub = glide(72, 36, 0.6, 6.5, 0.9);
	const out = mix(horn, swing, sub);
	soften(out, 0.004, 0.09);
	return out;
}

function warchiefHurt() {
	const out = new Float32Array(Math.ceil(0.75 * SR));
	addInto(out, 0, voice(118, 68, 0.52, { seed: 421, decay: 5.5, cutoff: 850, grit: 0.5, trem: 12, driveAmt: 4 }));
	for (const [f, a, d] of [[560, 0.3, 9], [842, 0.2, 12], [1260, 0.12, 16]]) {
		addInto(out, 0, partial(f, 0.6, d, a));
	}
	const wet = echo(out, 0.1, 0.25, 0.24);
	soften(wet, 0.003, 0.08);
	return wet;
}

function warchiefDeath() {
	const out = new Float32Array(Math.ceil(1.9 * SR));
	addInto(out, 0, voice(136, 38, 1.55, { seed: 431, decay: 1.7, cutoff: 780, grit: 0.5, trem: 6, driveAmt: 4.2, shape: 0.75 }));
	const clank = (at, base, seed) => {
		addInto(out, at, mix(
			partial(base, 0.5, 11, 0.5),
			partial(base, 0.4, 15, 0.3, 1.47),
			partial(base, 0.3, 20, 0.2, 2.31),
			lowpass(noiseBurst(0.06, seed, 4200, 50, 0.35), 5200),
		), 0.85);
	};
	clank(0.95, 540, 432);
	clank(1.14, 720, 433);
	clank(1.34, 410, 434);
	addInto(out, 1.05, glide(96, 28, 0.9, 5, 1.0));
	const wet = echo(echo(out, 0.15, 0.3, 0.3), 0.24, 0.18, 0.16);
	soften(wet, 0.006, 0.14);
	return wet;
}


// --- Ghouls: dry, hollow, restless -----------------------------------------

function ghoulAttack() {
	const rasp = voice(210, 140, 0.34, { seed: 611, decay: 7, cutoff: 1500, grit: 0.55, trem: 22, driveAmt: 2.8 });
	const claw = highpass(noiseBurst(0.18, 612, 5200, 30, 0.45), 1800);
	const out = mix(rasp, claw, rattle(0.2, 5, 613, 0.3));
	soften(out, 0.004, 0.06);
	return out;
}

function ghoulHurt() {
	const out = new Float32Array(Math.ceil(0.45 * SR));
	addInto(out, 0, voice(168, 104, 0.34, { seed: 621, decay: 9, cutoff: 1200, grit: 0.5, trem: 16, driveAmt: 2.6 }));
	addInto(out, 0.02, rattle(0.3, 6, 622, 0.3));
	const wet = echo(out, 0.12, 0.22, 0.2);
	soften(wet, 0.003, 0.06);
	return wet;
}


// --- Ghoul Head (Hollowmere raid boss): the ghouls' master -----------------

function ghoulheadAttack() {
	const out = new Float32Array(Math.ceil(0.85 * SR));
	// A graveyard-deep roar with a wet bone crack on top of it.
	addInto(out, 0, voice(124, 58, 0.72, { seed: 711, decay: 3.4, cutoff: 900, grit: 0.5, trem: 9, driveAmt: 4 }));
	addInto(out, 0, partial(58, 0.6, 5, 0.35, 1));
	addInto(out, 0.02, highpass(noiseBurst(0.06, 712, 4200, 55, 0.4), 1400));
	addInto(out, 0.1, rattle(0.5, 7, 713, 0.4));
	addInto(out, 0.12, glide(96, 34, 0.5, 8, 0.8));
	const wet = echo(out, 0.14, 0.26, 0.26);
	soften(wet, 0.004, 0.1);
	return wet;
}

function ghoulheadHurt() {
	const out = new Float32Array(Math.ceil(0.8 * SR));
	addInto(out, 0, voice(310, 150, 0.62, { seed: 721, decay: 5, cutoff: 2200, grit: 0.45, trem: 19, driveAmt: 3.4 }));
	addInto(out, 0, voice(78, 46, 0.7, { seed: 722, decay: 4, cutoff: 480, grit: 0.4, driveAmt: 3.2 }), 0.8);
	addInto(out, 0.04, rattle(0.5, 8, 723, 0.32));
	const wet = echo(out, 0.17, 0.3, 0.3);
	soften(wet, 0.004, 0.09);
	return wet;
}

function ghoulheadDeath() {
	const out = new Float32Array(Math.ceil(2.2 * SR));
	addInto(out, 0, voice(230, 55, 1.5, { seed: 731, decay: 1.9, cutoff: 1300, grit: 0.52, trem: 7, driveAmt: 4, shape: 0.8 }));
	addInto(out, 0.1, voice(90, 40, 1.7, { seed: 732, decay: 1.5, cutoff: 600, grit: 0.45, driveAmt: 3.6 }), 0.9);
	addInto(out, 0, rattle(1.6, 14, 733, 0.35));
	// A cracked crypt bell answers the fall.
	for (const [f, a, d] of [[132, 0.35, 1.5], [198, 0.24, 1.9], [267, 0.15, 2.3], [386, 0.09, 2.8]]) {
		addInto(out, 1.1, partial(f, 1.8, d, a));
	}
	addInto(out, 1.2, glide(84, 26, 0.8, 5, 1.0));
	const wet = echo(echo(out, 0.18, 0.32, 0.3), 0.29, 0.2, 0.2);
	soften(wet, 0.006, 0.16);
	return wet;
}


// --- Abyssal Death Knight: the dungeon boss --------------------------------

function abyssalAttack() {
	const out = new Float32Array(Math.ceil(1.15 * SR));
	addInto(out, 0.06, voice(920, 240, 0.68, { seed: 511, decay: 3.2, cutoff: 4200, grit: 0.32, trem: 17, driveAmt: 3.6 }));
	// Inharmonic partials: the soul being torn loose from the plate.
	for (const [f, a, d] of [[742, 0.28, 5], [1054, 0.2, 6], [1489, 0.14, 8], [2211, 0.09, 10]]) {
		addInto(out, 0, partial(f, 1.0, d, a, 1, 0.02));
	}
	addInto(out, 0, glide(74, 28, 0.7, 7, 0.9));
	addInto(out, 0, highpass(lowpass(noiseBurst(0.7, 512, 2600, 6, 0.5), 3200), 260));
	const wet = echo(out, 0.17, 0.3, 0.3);
	soften(wet, 0.004, 0.12);
	return wet;
}

function abyssalHurt() {
	const out = new Float32Array(Math.ceil(0.95 * SR));
	addInto(out, 0, voice(82, 50, 0.55, { seed: 521, decay: 5, cutoff: 520, grit: 0.34, driveAmt: 3.2 }));
	for (const [f, a, d] of [[421, 0.32, 6], [637, 0.22, 8], [901, 0.14, 10], [1337, 0.08, 12]]) {
		addInto(out, 0, partial(f, 0.9, d, a));
	}
	addInto(out, 0, lowpass(noiseBurst(0.4, 522, 700, 8, 0.4), 1200));
	const wet = echo(out, 0.19, 0.34, 0.32);
	soften(wet, 0.004, 0.1);
	return wet;
}

function abyssalDeath() {
	const out = new Float32Array(Math.ceil(2.6 * SR));
	// Detuned choir of the damned swelling underneath the death rattle.
	for (const [f, a] of [[55, 0.5], [82.4, 0.4], [110, 0.32], [116.5, 0.22]]) {
		addInto(out, 0, voice(f, f * 0.94, 1.6, {
			seed: 530 + Math.round(f), decay: 1.1, cutoff: 700, grit: 0.2, driveAmt: 2.4, attack: 0.06,
		}), a);
	}
	addInto(out, 0.15, voice(880, 120, 1.2, { seed: 541, decay: 1.9, cutoff: 3600, grit: 0.34, trem: 11, driveAmt: 4 }));
	// A bell toll for the fallen knight.
	for (const [f, a, d] of [[174, 0.4, 1.6], [261, 0.26, 2.1], [391, 0.16, 2.6], [583, 0.1, 3.2]]) {
		addInto(out, 0.7, partial(f, 2.0, d, a));
	}
	addInto(out, 1.5, glide(92, 26, 0.8, 5, 1.0));
	addInto(out, 1.55, lowpass(noiseBurst(0.8, 542, 800, 5, 0.5), 1100));
	const wet = echo(echo(out, 0.2, 0.34, 0.32), 0.33, 0.2, 0.2);
	soften(wet, 0.008, 0.2);
	return wet;
}

function abyssalRoar() {
	const out = new Float32Array(Math.ceil(2.2 * SR));
	// A sub-bass swell rising out of the floor of the world.
	const swell = glide(38, 62, 1.5, 1.2, 1.0);
	for (let i = 0; i < swell.length; i++) swell[i] *= Math.min(1, i / (0.6 * SR));
	addInto(out, 0, swell);
	for (const [f, a] of [[62, 0.5], [93, 0.36], [124, 0.28]]) {
		addInto(out, 0, voice(f, f * 1.35, 1.6, {
			seed: 550 + Math.round(f), decay: 1.3, cutoff: 850, grit: 0.3, trem: 5, driveAmt: 3.4, attack: 0.25,
		}), a);
	}
	addInto(out, 0.45, voice(300, 1150, 1.1, { seed: 561, decay: 1.4, cutoff: 3800, grit: 0.28, trem: 14, driveAmt: 4 }));
	addInto(out, 1.3, glide(100, 30, 0.7, 6, 1.0));
	for (const [f, a, d] of [[214, 0.3, 2.0], [321, 0.2, 2.6], [472, 0.12, 3.2]]) {
		addInto(out, 1.25, partial(f, 1.6, d, a));
	}
	const wet = echo(echo(out, 0.18, 0.32, 0.3), 0.3, 0.18, 0.18);
	soften(wet, 0.01, 0.2);
	return wet;
}


// ---------------------------------------------------------------------------
// Render
// ---------------------------------------------------------------------------

const SOUNDS = [
	["enemy_attack.wav", enemyAttack, 0.85],
	["monster_defeat.wav", monsterDefeat, 0.9],
	["mob_hurt.wav", mobHurt, 0.8],
	["ghoul_death.wav", ghoulDeath, 0.88],
	["knight_death.wav", knightDeath, 0.88],
	["wolf_hurt.wav", wolfHurt, 0.8],
	["shield_impact.wav", shieldImpact, 0.85],
	["rampart.wav", rampart, 0.82],
	["reflect.wav", reflect, 0.8],
	["item_pickup.wav", itemPickup, 0.78],
	["bush_rustle.wav", bushRustle, 0.7],
	["raana_appear.wav", raanaAppear, 0.8],
	["chest_open.wav", chestOpen, 0.8],
	["door_open.wav", doorOpen, 0.8],
	["goblin_attack.wav", goblinAttack, 0.86],
	["goblin_hurt.wav", goblinHurt, 0.84],
	["goblin_death.wav", goblinDeath, 0.88],
	["orc_attack.wav", orcAttack, 0.88],
	["orc_hurt.wav", orcHurt, 0.86],
	["orc_death.wav", orcDeath, 0.9],
	["warchief_attack.wav", warchiefAttack, 0.9],
	["warchief_hurt.wav", warchiefHurt, 0.88],
	["warchief_death.wav", warchiefDeath, 0.9],
	["ghoul_attack.wav", ghoulAttack, 0.84],
	["ghoul_hurt.wav", ghoulHurt, 0.82],
	["ghoulhead_attack.wav", ghoulheadAttack, 0.9],
	["ghoulhead_hurt.wav", ghoulheadHurt, 0.88],
	["ghoulhead_death.wav", ghoulheadDeath, 0.9],
	["abyssal_attack.wav", abyssalAttack, 0.9],
	["abyssal_hurt.wav", abyssalHurt, 0.88],
	["abyssal_death.wav", abyssalDeath, 0.92],
	["abyssal_roar.wav", abyssalRoar, 0.92],
];

for (const [name, render, peak] of SOUNDS) {
	const path = writeWav(name, render(), peak);
	console.log(`${name.padEnd(20)} ${describe(path)}`);
}
console.log(`\n${SOUNDS.length} files written to assets/audio/sfx/`);
