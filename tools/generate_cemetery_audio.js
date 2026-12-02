#!/usr/bin/env node
/**
 * Generates the looping Hollowmere Cemetery music (ambience + Ghoul Head boss).
 *
 * Everything is synthesised from scratch (no samples, no ffmpeg), so it runs
 * with the Bun that ships with the project tooling:
 *
 *     bun tools/generate_cemetery_audio.js
 *
 * Output (assets/audio/music/):
 *   cemetery_ambience.wav  (~34 s seamless stereo loop) cold night wind, dead
 *                          branches creaking, distant crows, a mournful low
 *                          string pad, dry leaves and a far church bell.
 *   cemetery_boss.wav      (~26 s seamless stereo loop) funeral drum, a
 *                          dissonant low choir and creeping high strings for
 *                          the Ghoul Head.
 *
 * The cemetery must not borrow Whispering Woods' day ambience, and its raid
 * boss must not borrow the rain cinematic.
 */
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SR = 22050;
const TAU = Math.PI * 2;
const TAIL_SEC = 3.0; // crossfaded into the head so each loop has no seam
const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const OUT_DIR = join(ROOT, "assets", "audio", "music");

/** Frame count of the track currently being rendered. */
let N = 0;

function beginTrack(seconds) {
	N = Math.ceil((seconds + TAIL_SEC) * SR);
	return [new Float32Array(N), new Float32Array(N)];
}

// ---------------------------------------------------------------------------
// DSP helpers
// ---------------------------------------------------------------------------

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

function addStereo(dst, startSec, src, pan = 0.5, gain = 1) {
	addInto(dst[0], startSec, src, gain * (1 - pan));
	addInto(dst[1], startSec, src, gain * pan);
}

function echo(sig, delaySec = 0.2, feedback = 0.32, mix = 0.3) {
	const out = sig.slice();
	const d = Math.round(delaySec * SR);
	for (let i = d; i < out.length; i++) out[i] += out[i - d] * feedback * mix;
	return out;
}

/** A struck bell: inharmonic partials over one root. */
function bell(root, seconds, ratios, gain = 1) {
	const n = Math.ceil(seconds * SR);
	const out = new Float32Array(n);
	for (const [ratio, amp, decay] of ratios) {
		for (let i = 0; i < n; i++) {
			const tt = i / SR;
			out[i] += Math.sin(TAU * root * ratio * tt) * Math.exp(-tt * decay) * amp;
		}
	}
	return out.map((v) => v * gain);
}

/** A short voiced croak/caw; the basis of the crows. */
function caw(base, seconds, seed) {
	const n = Math.ceil(seconds * SR);
	const out = new Float32Array(n);
	const rnd = noiseSource(seed);
	let phase = 0;
	for (let i = 0; i < n; i++) {
		const tt = i / SR;
		const p = tt / seconds;
		const f = base * (1 - 0.3 * p) * (1 + 0.03 * Math.sin(TAU * 28 * tt));
		phase += (TAU * f) / SR;
		const saw = 2 * ((phase / TAU) % 1) - 1;
		const env = Math.min(1, tt / 0.015) * Math.exp(-tt * 9);
		out[i] = (saw * 0.65 + rnd() * 0.2 + Math.sin(phase * 2) * 0.15) * env;
	}
	return bandpass(out, 480, 2400);
}

// ---------------------------------------------------------------------------
// Cemetery ambience
// ---------------------------------------------------------------------------

function nightWind() {
	const out = beginTrack(34);
	[noise(101), noise(102)].forEach((raw, ch) => {
		const low = lowpass(raw, 300);
		const whistle = bandpass(raw, 900, 2200);
		for (let i = 0; i < N; i++) {
			const t = i / SR;
			const s = 0.4 + 0.6 * (0.65 * (0.5 + 0.5 * Math.sin(TAU * 0.055 * t + ch * 2.2))
				+ 0.35 * (0.5 + 0.5 * Math.sin(TAU * 0.11 * t + 1.1 + ch)));
			const gust = Math.pow(0.5 + 0.5 * Math.sin(TAU * 0.031 * t + ch), 2);
			out[ch][i] = low[i] * s * 0.42 + whistle[i] * gust * 0.05;
		}
	});
	return out;
}

function deadPad() {
	const out = beginTrack(34);
	// A minor, low and slow: A1, C2, E2, A2 with a slow swell.
	for (const [f, amp] of [[55.0, 0.5], [65.41, 0.38], [82.41, 0.3], [110.0, 0.16]]) {
		for (const cents of [-6, 6]) {
			const fr = f * Math.pow(2, cents / 1200);
			const ph = (f * 2.3) % TAU;
			for (let i = 0; i < N; i++) {
				const t = i / SR;
				const swell = 0.6 + 0.4 * Math.sin(TAU * 0.037 * t + ph);
				const v = (Math.sin(TAU * fr * t + ph) + 0.25 * Math.sin(TAU * fr * 2 * t)) * amp * swell;
				out[0][i] += v * 0.9;
				out[1][i] += v * (0.75 + 0.25 * Math.sin(TAU * 0.021 * t + 2.0));
			}
		}
	}
	for (const ch of out) {
		const lp = lowpass(ch, 420);
		for (let i = 0; i < N; i++) ch[i] = lp[i] * 0.3;
	}
	return out;
}

function crows() {
	const out = beginTrack(34);
	const rnd = noiseSource(111);
	let at = 2.0;
	while (at < 34 + TAIL_SEC - 2.0) {
		const calls = 2 + Math.floor(rnd() * 3);
		const base = 620 + rnd() * 260;
		for (let k = 0; k < calls; k++) {
			addStereo(out, at + k * (0.19 + rnd() * 0.06), caw(base * (0.95 + rnd() * 0.1), 0.15, 120 + k), 0.2 + rnd() * 0.5, 0.09);
		}
		at += 6.0 + rnd() * 8.0;
	}
	return out;
}

function creakingBranches() {
	const out = beginTrack(34);
	const rnd = noiseSource(131);
	let at = 4.0;
	while (at < 34 + TAIL_SEC - 3.0) {
		const seconds = 0.9 + rnd() * 0.8;
		const n = Math.ceil(seconds * SR);
		const creak = new Float32Array(n);
		const raw = noise(140 + Math.floor(rnd() * 50));
		const r0 = 180 + rnd() * 140;
		const lp = lowpass(raw, 1100);
		for (let i = 0; i < n; i++) {
			const tt = i / SR;
			const p = tt / seconds;
			const f = r0 * (1 + 0.25 * p) * (1 + 0.12 * Math.sin(TAU * 11 * tt));
			const env = Math.sin(Math.PI * p) ** 1.5;
			creak[i] = (Math.sin(TAU * f * tt) * 0.5 + lp[i] * 0.5) * env;
		}
		addStereo(out, at, echo(creak, 0.27, 0.4, 0.35), 0.1 + rnd() * 0.8, 0.16);
		at += 5.5 + rnd() * 7.0;
	}
	return out;
}

function leaves() {
	const out = beginTrack(34);
	const rnd = noiseSource(151);
	let at = 1.5;
	while (at < 34 + TAIL_SEC - 1.0) {
		const n = Math.ceil(0.5 * SR);
		const src = noise(160 + Math.floor(rnd() * 60)).subarray(0, n);
		const s = bandpass(src, 2400, 6200);
		const env = new Float32Array(n);
		for (let i = 0; i < n; i++) env[i] = Math.sin(Math.PI * (i / n)) ** 2;
		for (let i = 0; i < n; i++) s[i] *= env[i];
		addStereo(out, at, s, 0.1 + rnd() * 0.8, 0.1);
		at += 3.0 + rnd() * 5.0;
	}
	return out;
}

function churchBells() {
	const out = beginTrack(34);
	const rnd = noiseSource(171);
	let at = 5.0;
	while (at < 34 + TAIL_SEC - 4.0) {
		const root = 96 + rnd() * 26;
		const struck = bell(root, 4.0, [[1, 0.6, 1.1], [1.5, 0.32, 1.4], [2.02, 0.22, 1.8], [2.9, 0.12, 2.3]]);
		addStereo(out, at, lowpass(echo(struck, 0.29, 0.42, 0.38), 1300), 0.35 + rnd() * 0.3, 0.13);
		at += 13.0 + rnd() * 8.0;
	}
	return out;
}

// ---------------------------------------------------------------------------
// Ghoul Head boss theme
// ---------------------------------------------------------------------------

function funeralDrums() {
	const out = beginTrack(26);
	const hit = (start, amp) => {
		const n = Math.ceil(1.1 * SR);
		const drum = new Float32Array(n);
		let phase = 0;
		for (let i = 0; i < n; i++) {
			const tt = i / SR;
			const f = 72 * Math.exp(-tt * 5.5) + 34;
			phase += (TAU * f) / SR;
			drum[i] = Math.sin(phase) * Math.exp(-tt * 3.4) * amp;
		}
		const body = lowpass(noise(181 + Math.round(start * 10)).subarray(0, n), 700);
		for (let i = 0; i < n; i++) drum[i] += body[i] * Math.exp(-(i / SR) * 16) * 0.35 * amp;
		return drum;
	};
	for (let beat = 0; beat < 13; beat++) {
		addInto(out[0], beat * 2.0, hit(beat, beat % 4 === 0 ? 1.0 : 0.55), 1.0);
		addInto(out[1], beat * 2.0, hit(beat, beat % 4 === 0 ? 1.0 : 0.55), 1.0);
	}
	// Heartbeat double-thump between the drums.
	for (let beat = 0; beat < 13; beat++) {
		addInto(out[0], beat * 2.0 + 0.42, hit(beat, 0.22), 0.9);
		addInto(out[1], beat * 2.0 + 0.42, hit(beat, 0.22), 0.9);
	}
	for (let ch = 0; ch < 2; ch++) {
		const wet = echo(out[ch], 0.33, 0.28, 0.25);
		for (let i = 0; i < N; i++) out[ch][i] = wet[i] * 0.55;
	}
	return out;
}

function dreadChoir() {
	const out = beginTrack(26);
	// A minor with a grinding minor-second: the choir never resolves.
	for (const [f, amp] of [[55.0, 0.5], [58.27, 0.34], [82.41, 0.3], [87.31, 0.2], [110.0, 0.14]]) {
		for (const cents of [-9, 9]) {
			const fr = f * Math.pow(2, cents / 1200);
			const ph = (f * 1.9) % TAU;
			for (let i = 0; i < N; i++) {
				const t = i / SR;
				const vib = 1 + 0.004 * Math.sin(TAU * 4.2 * t + ph);
				const trem = 0.62 + 0.38 * Math.sin(TAU * 0.09 * t + ph);
				const v = Math.sin(TAU * fr * vib * t + ph) * trem * amp;
				out[0][i] += v;
				out[1][i] += v * (0.8 + 0.2 * Math.sin(TAU * 0.05 * t + 1.7));
			}
		}
	}
	for (const ch of out) {
		const lp = lowpass(ch, 520);
		for (let i = 0; i < N; i++) ch[i] = lp[i] * 0.28;
	}
	return out;
}

function creepingStrings() {
	const out = beginTrack(26);
	for (const [f, amp] of [[440.0, 0.35], [523.25, 0.28], [659.25, 0.2]]) {
		for (const ch of [0, 1]) {
			for (let i = 0; i < N; i++) {
				const t = i / SR;
				const trem = 0.5 + 0.5 * Math.sin(TAU * 7.5 * t + ch);
				const swell = 0.3 + 0.7 * (0.5 + 0.5 * Math.sin(TAU * 0.06 * t + ch * 2.0));
				out[ch][i] += Math.sin(TAU * f * t + ch * 1.1) * trem * swell * amp * 0.5;
			}
		}
	}
	return out;
}

function bossBells() {
	const out = beginTrack(26);
	const struck = bell(110, 3.6, [[1, 0.5, 1.2], [1.51, 0.28, 1.6], [2.03, 0.18, 2.0], [2.94, 0.1, 2.5]]);
	for (const at of [1.0, 9.0, 17.0]) {
		addStereo(out, at, lowpass(echo(struck, 0.3, 0.4, 0.36), 1200), 0.5, 0.12);
	}
	return out;
}

// ---------------------------------------------------------------------------
// Mix, loop, write
// ---------------------------------------------------------------------------

function mixLayers(layers) {
	const out = [new Float32Array(N), new Float32Array(N)];
	for (const layer of layers) {
		for (let ch = 0; ch < 2; ch++) {
			for (let i = 0; i < N; i++) out[ch][i] += layer[ch][i];
		}
	}
	return out;
}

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

function writeWav(name, left, right, peak = 0.8) {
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
	data.writeUInt16LE(1, 20);
	data.writeUInt16LE(2, 22);
	data.writeUInt32LE(SR, 24);
	data.writeUInt32LE(SR * 4, 28);
	data.writeUInt16LE(4, 32);
	data.writeUInt16LE(16, 34);
	data.write("data", 36, "ascii");
	data.writeUInt32LE(frames * 4, 40);
	for (let i = 0; i < frames; i++) {
		const l = Math.tanh(left[i] * gain * 1.1);
		const r = Math.tanh(right[i] * gain * 1.1);
		data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, l)) * 32767), 44 + i * 4);
		data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, r)) * 32767), 46 + i * 4);
	}
	mkdirSync(OUT_DIR, { recursive: true });
	const path = join(OUT_DIR, name);
	writeFileSync(path, data);
	const check = readFileSync(path);
	if (check.toString("ascii", 0, 4) !== "RIFF" || check.toString("ascii", 8, 12) !== "WAVE") {
		throw new Error(`bad WAV header: ${path}`);
	}
	return { path, seconds: frames / SR };
}

// Ambience: wind + pad + crows + creaks + leaves + bells.
let bed = mixLayers([nightWind(), deadPad(), crows(), creakingBranches(), leaves(), churchBells()]);
let looped = makeLoop(bed);
let info = writeWav("cemetery_ambience.wav", looped[0], looped[1]);
console.log(`${info.path}  ${SR} Hz / 2 ch / 16 bit / ${info.seconds.toFixed(2)} s loop`);

// Boss theme: drums + choir + strings + bells.
bed = mixLayers([funeralDrums(), dreadChoir(), creepingStrings(), bossBells()]);
looped = makeLoop(bed);
info = writeWav("cemetery_boss.wav", looped[0], looped[1]);
console.log(`${info.path}  ${SR} Hz / 2 ch / 16 bit / ${info.seconds.toFixed(2)} s loop`);
