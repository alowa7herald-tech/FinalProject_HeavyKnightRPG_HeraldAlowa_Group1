#!/usr/bin/env node
/**
 * Generates the looping dungeon ambience for new_dungeon.tscn.
 *
 * Everything is synthesised from scratch (no samples, no ffmpeg), so it runs
 * with the Bun that ships with the project tooling:
 *
 *     bun tools/generate_dungeon_ambience.js
 *
 * Output:
 *   assets/audio/music/dungeon_ambience.wav  (~36 s, seamless stereo loop)
 *
 * Layers: a deep sub-bass drone, wind breathing through stone corridors,
 * airy whispers, sparse water drips, distant chains and the odd far-off bell.
 * The forest ambience is deliberately absent — the dungeon must not sound
 * like the woods above it.
 */
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SR = 22050;
const LOOP_SEC = 36.0;
const TAIL_SEC = 4.0; // crossfaded into the head so the loop has no seam
const TAU = Math.PI * 2;
const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const OUT_DIR = join(ROOT, "assets", "audio", "music");
const OUT = join(OUT_DIR, "dungeon_ambience.wav");

const N = Math.ceil((LOOP_SEC + TAIL_SEC) * SR);
const t = new Float32Array(N);
for (let i = 0; i < N; i++) t[i] = i / SR;

// ---------------------------------------------------------------------------
// DSP helpers
// ---------------------------------------------------------------------------

/** Deterministic noise so regenerating never changes the sound. */
function noiseSource(seed) {
	let s = seed >>> 0;
	return () => {
		s = (s * 1664525 + 1013904223) >>> 0;
		return (s / 4294967296) * 2 - 1;
	};
}

function noise(seed) {
	const out = new Float32Array(N);
	const rnd = noiseSource(seed);
	for (let i = 0; i < N; i++) out[i] = rnd();
	return out;
}

function lowpass(sig, cutoff) {
	const out = new Float32Array(sig.length);
	const a = 1 - Math.exp((-TAU * cutoff) / SR);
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

function bandpass(sig, lo, hi) {
	return highpass(lowpass(sig, hi), lo);
}

function addInto(dst, startSec, src, gain = 1) {
	const start = Math.max(0, Math.round(startSec * SR));
	const end = Math.min(dst.length, start + src.length);
	for (let i = start; i < end; i++) dst[i] += src[i - start] * gain;
}

function echo(sig, delaySec = 0.17, feedback = 0.3, mix = 0.28) {
	const out = sig.slice();
	const d = Math.round(delaySec * SR);
	for (let i = d; i < out.length; i++) out[i] += out[i - d] * feedback * mix;
	return out;
}

function stereo() {
	return [new Float32Array(N), new Float32Array(N)];
}

function addStereo(dst, startSec, srcMono, pan = 0.5, gain = 1) {
	addInto(dst[0], startSec, srcMono, gain * (1 - pan));
	addInto(dst[1], startSec, srcMono, gain * pan);
}

// ---------------------------------------------------------------------------
// Layers
// ---------------------------------------------------------------------------

/** Sub-bass drone: detuned sines that beat slowly against each other. */
function drone() {
	const out = stereo();
	for (const [f, amp] of [[36.71, 0.5], [55.0, 0.32], [73.42, 0.2], [110.0, 0.09]]) {
		for (const cents of [-8, 8]) {
			const fr = f * Math.pow(2, cents / 1200);
			const rate = 0.028 + ((f * 7) % 5) * 0.008;
			const ph = (f * 1.7) % TAU;
			for (let i = 0; i < N; i++) {
				const tt = t[i];
				const v = Math.sin(TAU * fr * tt + ph) * amp;
				out[0][i] += v * (0.62 + 0.38 * Math.sin(TAU * rate * tt + ph));
				out[1][i] += v * (0.62 + 0.38 * Math.sin(TAU * rate * tt + ph + 1.4));
			}
		}
	}
	for (const ch of out) {
		const lp = lowpass(ch, 210);
		for (let i = 0; i < N; i++) ch[i] = lp[i] * 0.34;
	}
	return out;
}

/** Wind moving through stone: low rumble that swells and fades. */
function stoneWind() {
	const out = stereo();
	const swellA = 0.06;
	const swellB = 0.11;
	[noise(11), noise(12)].forEach((raw, ch) => {
		const lp = lowpass(raw, 190);
		for (let i = 0; i < N; i++) {
			const tt = t[i];
			const s = 0.45 + 0.55 * (0.6 * (0.5 + 0.5 * Math.sin(TAU * swellA * tt + ch * 2.1))
				+ 0.4 * (0.5 + 0.5 * Math.sin(TAU * swellB * tt + 1.7 + ch)));
			out[ch][i] = lp[i] * s * 0.5;
		}
	});
	return out;
}

/** Airy whispers: a narrow band of noise sliding past the ear. */
function whispers() {
	const out = stereo();
	[noise(21), noise(22)].forEach((raw, ch) => {
		const bp = bandpass(raw, 650, 2300);
		for (let i = 0; i < N; i++) {
			const tt = t[i];
			const gust = Math.pow(0.5 + 0.5 * Math.sin(TAU * 0.045 * tt + ch * 2.6), 3);
			const flutter = 0.7 + 0.3 * Math.sin(TAU * 2.7 * tt + ch * 1.1);
			out[ch][i] = bp[i] * gust * flutter * 0.055;
		}
	});
	return out;
}

/** Sparse water dripping off the ceiling. */
function drips() {
	const out = stereo();
	const rnd = noiseSource(31);
	let at = 1.2;
	while (at < LOOP_SEC + TAIL_SEC - 0.5) {
		const f = 900 + rnd() * 1200;
		const n = Math.ceil(0.16 * SR);
		const drop = new Float32Array(n);
		let phase = 0;
		for (let i = 0; i < n; i++) {
			const tt = i / SR;
			const fr = f + 700 * Math.exp(-tt * 55);
			phase += (TAU * fr) / SR;
			drop[i] = Math.sin(phase) * Math.exp(-tt * 30) * 0.5;
		}
		const wet = echo(drop, 0.23, 0.45, 0.4);
		addStereo(out, at, wet, 0.15 + rnd() * 0.7, 0.14);
		at += 1.4 + rnd() * 4.2;
	}
	return out;
}

/** Distant chains shifting somewhere in the dark. */
function chains() {
	const out = stereo();
	const rnd = noiseSource(41);
	let at = 3.0;
	while (at < LOOP_SEC + TAIL_SEC - 2.0) {
		const n = Math.ceil(1.6 * SR);
		const clink = new Float32Array(n);
		const count = 2 + Math.floor(rnd() * 3);
		for (let k = 0; k < count; k++) {
			const base = 380 + rnd() * 900;
			const off = at + k * 0.09;
			const start = Math.round((off - at) * SR);
			const len = Math.ceil(0.7 * SR);
			for (let i = 0; i < len; i++) {
				const tt = i / SR;
				const v = Math.sin(TAU * base * tt) * 0.5
					+ Math.sin(TAU * base * 1.63 * tt) * 0.28
					+ Math.sin(TAU * base * 2.41 * tt) * 0.16;
				clink[start + i] += v * Math.exp(-tt * 7) * 0.16 * (1 - k / (count + 1));
			}
		}
		addStereo(out, at, echo(lowpass(clink, 3000), 0.31, 0.4, 0.38), 0.2 + rnd() * 0.6, 0.2);
		at += 7.0 + rnd() * 9.0;
	}
	return out;
}

/** A far-off bell, once in a while, for depth. */
function farBell() {
	const out = stereo();
	const rnd = noiseSource(51);
	let at = 6.0;
	while (at < LOOP_SEC + TAIL_SEC - 3.0) {
		const n = Math.ceil(3.2 * SR);
		const bell = new Float32Array(n);
		const root = 88 + rnd() * 30;
		for (const [ratio, amp, decay] of [[1, 0.6, 1.3], [1.5, 0.3, 1.7], [2.02, 0.2, 2.2], [2.9, 0.12, 2.8]]) {
			for (let i = 0; i < n; i++) {
				const tt = i / SR;
				bell[i] += Math.sin(TAU * root * ratio * tt) * Math.exp(-tt * decay) * amp;
			}
		}
		addStereo(out, at, lowpass(echo(bell, 0.27, 0.42, 0.4), 1400), 0.35 + rnd() * 0.3, 0.1);
		at += 15.0 + rnd() * 8.0;
	}
	return out;
}

/** An occasional low groan of settling stone. */
function groans() {
	const out = stereo();
	const rnd = noiseSource(61);
	let at = 9.0;
	while (at < LOOP_SEC + TAIL_SEC - 2.0) {
		const n = Math.ceil(2.0 * SR);
		const g = new Float32Array(n);
		const f0 = 46 + rnd() * 22;
		let phase = 0;
		for (let i = 0; i < n; i++) {
			const tt = i / SR;
			const p = tt / 2.0;
			const fr = f0 + (f0 * 0.72) * p + 1.6 * Math.sin(TAU * 0.7 * tt);
			phase += (TAU * fr) / SR;
			const env = Math.sin(Math.PI * Math.min(1, p)) ** 1.6;
			g[i] = (Math.sin(phase) + 0.4 * Math.sin(phase * 2)) * env;
		}
		addStereo(out, at, lowpass(echo(g, 0.34, 0.35, 0.35), 320), rnd() * 0.8 + 0.1, 0.16);
		at += 9.0 + rnd() * 8.0;
	}
	return out;
}

// ---------------------------------------------------------------------------
// Mix, loop, write
// ---------------------------------------------------------------------------

function mixLayers(layers) {
	const out = stereo();
	for (const layer of layers) {
		for (let ch = 0; ch < 2; ch++) {
			for (let i = 0; i < N; i++) out[ch][i] += layer[ch][i];
		}
	}
	return out;
}

/** Crossfade the tail into the head so the file loops without a seam. */
function makeLoop(stereoIn) {
	const tail = Math.round(TAIL_SEC * SR);
	const bodyLen = N - tail;
	const out = [new Float32Array(bodyLen), new Float32Array(bodyLen)];
	for (let ch = 0; ch < 2; ch++) {
		out[ch].set(stereoIn[ch].subarray(0, bodyLen));
		for (let i = 0; i < tail; i++) {
			const f = i / tail;
			out[ch][i] = out[ch][i] * f + stereoIn[ch][bodyLen + i] * (1 - f);
		}
	}
	return out;
}

function writeWavStereo(left, right, peak = 0.8) {
	let max = 0;
	for (let i = 0; i < left.length; i++) max = Math.max(max, Math.abs(left[i]), Math.abs(right[i]));
	const gain = max > 1e-6 ? peak / max : 0;
	const frames = left.length;
	const data = Buffer.alloc(44 + frames * 4);
	data.write("RIFF", 0, "ascii");
	data.writeUInt32LE(36 + frames * 4, 4);
	data.write("WAVE", 8, "ascii");
	data.write("fmt ", 12, "ascii");
	data.writeUInt32LE(16, 16);
	data.writeUInt16LE(1, 20);       // PCM
	data.writeUInt16LE(2, 22);       // stereo
	data.writeUInt32LE(SR, 24);
	data.writeUInt32LE(SR * 4, 28);  // byte rate
	data.writeUInt16LE(4, 32);       // block align
	data.writeUInt16LE(16, 34);      // bits
	data.write("data", 36, "ascii");
	data.writeUInt32LE(frames * 4, 40);
	for (let i = 0; i < frames; i++) {
		const l = Math.tanh(left[i] * gain * 1.1);
		const r = Math.tanh(right[i] * gain * 1.1);
		data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, l)) * 32767), 44 + i * 4);
		data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, r)) * 32767), 46 + i * 4);
	}
	mkdirSync(OUT_DIR, { recursive: true });
	writeFileSync(OUT, data);
	return frames / SR;
}

const bed = mixLayers([drone(), stoneWind(), whispers(), drips(), chains(), farBell(), groans()]);
const looped = makeLoop(bed);
const seconds = writeWavStereo(looped[0], looped[1]);

const check = readFileSync(OUT);
if (check.toString("ascii", 0, 4) !== "RIFF" || check.toString("ascii", 8, 12) !== "WAVE") {
	throw new Error("bad WAV header");
}
console.log(`wrote ${OUT}  ${SR} Hz / 2 ch / 16 bit / ${seconds.toFixed(2)} s loop`);
