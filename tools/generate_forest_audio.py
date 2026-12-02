#!/usr/bin/env python3
"""Generates the looping forest ambience for the Whispering Woods scene.

Everything is synthesised from scratch (no samples). Requires numpy, scipy
and ffmpeg.

    python3 tools/generate_forest_audio.py

Output:
    assets/audio/music/forest_ambience.ogg  (~36 s, seamless loop)

Layers: soft wind, rustling leaves, a gentle drifting pad, bird calls,
and the odd drip left over from the rain.
"""
import os
import subprocess
import tempfile
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter

SR = 44100
LOOP_SEC = 36.0
TAIL_SEC = 3.0  # crossfaded into the start so the loop has no seam
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio", "music", "forest_ambience.ogg")
rng = np.random.default_rng(7)

N = int((LOOP_SEC + TAIL_SEC) * SR)
t = np.arange(N) / SR


def midi(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def lowpass(x, hz, order=2):
    b, a = butter(order, hz / (SR / 2), btype="low")
    return lfilter(b, a, x)


def highpass(x, hz, order=2):
    b, a = butter(order, hz / (SR / 2), btype="high")
    return lfilter(b, a, x)


def bandpass(x, lo, hi, order=2):
    b, a = butter(order, [lo / (SR / 2), hi / (SR / 2)], btype="band")
    return lfilter(b, a, x)


def slow_lfo(rate, phase=0.0):
    return 0.5 + 0.5 * np.sin(2 * np.pi * rate * t + phase)


def stereo_noise():
    return rng.standard_normal(N), rng.standard_normal(N)


# --- Wind: low rumble that breathes in and out ------------------------------
def wind():
    out = []
    for n in stereo_noise():
        w = lowpass(n, 420) * 2.2
        swell = 0.35 + 0.65 * (0.6 * slow_lfo(0.07, rng.uniform(0, 6)) + 0.4 * slow_lfo(0.13, rng.uniform(0, 6)))
        out.append(w * swell)
    return np.stack(out, axis=1) * 0.55


# --- Leaves: airy high rustle that comes and goes ---------------------------
def leaves():
    out = []
    for n in stereo_noise():
        r = bandpass(n, 2500, 7500) * 1.6
        gust = slow_lfo(0.09, rng.uniform(0, 6)) ** 2
        flutter = 0.6 + 0.4 * np.sin(2 * np.pi * rng.uniform(3, 6) * t + rng.uniform(0, 6))
        out.append(r * gust * flutter)
    return np.stack(out, axis=1) * 0.09


# --- Pad: quiet D-major-ish drone with slow swells --------------------------
def pad():
    sig = np.zeros(N)
    for m, g in ((38, 0.5), (45, 0.4), (50, 0.35), (54, 0.25), (57, 0.22)):
        for cents in (-6, 6):
            f = midi(m) * 2 ** (cents / 1200)
            sig += g * np.sin(2 * np.pi * f * t + rng.uniform(0, 6))
    sig *= 0.4 + 0.6 * slow_lfo(0.05, 1.0)
    sig = lowpass(sig, 900)
    left = sig * (0.8 + 0.2 * slow_lfo(0.03))
    right = sig * (0.8 + 0.2 * slow_lfo(0.03, 3.0))
    return np.stack([left, right], axis=1) * 0.045


# --- Birds: short glissando chirps in little phrases ------------------------
def chirp(sec, f0, f1, wobble=0.0):
    n = int(sec * SR)
    tt = np.arange(n) / SR
    freq = np.linspace(f0, f1, n) * (1 + wobble * np.sin(2 * np.pi * 38 * tt))
    phase = 2 * np.pi * np.cumsum(freq) / SR
    env = np.sin(np.pi * np.arange(n) / n) ** 1.5
    return (np.sin(phase) + 0.25 * np.sin(2 * phase)) * env


def birds():
    out = np.zeros((N, 2))
    time = 1.5
    while time < LOOP_SEC + TAIL_SEC - 2.0:
        base = rng.uniform(2400, 4200)
        pan = rng.uniform(0.15, 0.85)
        kind = rng.integers(0, 3)
        notes = rng.integers(2, 6)
        cursor = time
        for k in range(notes):
            if kind == 0:    # rising whistle
                c = chirp(rng.uniform(0.08, 0.14), base, base * rng.uniform(1.15, 1.4))
            elif kind == 1:  # falling whistle
                c = chirp(rng.uniform(0.1, 0.18), base * 1.3, base * rng.uniform(0.8, 1.0))
            else:            # trill
                c = chirp(rng.uniform(0.05, 0.08), base, base * 1.1, wobble=0.04)
            i = int(cursor * SR)
            if i + len(c) >= N:
                break
            out[i:i + len(c), 0] += c * (1 - pan)
            out[i:i + len(c), 1] += c * pan
            cursor += len(c) / SR + rng.uniform(0.05, 0.12)
        time = cursor + rng.uniform(3.0, 8.5)
    return out * 0.05


# --- Drips: leftover rain falling from the leaves ---------------------------
def drips():
    out = np.zeros((N, 2))
    time = 2.0
    while time < LOOP_SEC + TAIL_SEC - 1.0:
        n = int(0.09 * SR)
        tt = np.arange(n) / SR
        f = rng.uniform(900, 1800)
        d = np.sin(2 * np.pi * (f + 600 * np.exp(-tt * 60)) * tt) * np.exp(-tt * 38)
        pan = rng.uniform(0.2, 0.8)
        i = int(time * SR)
        if i + n < N:
            out[i:i + n, 0] += d * (1 - pan)
            out[i:i + n, 1] += d * pan
        time += rng.uniform(1.8, 6.5)
    return out * 0.05


def make_loop(stereo):
    """Crossfade the tail into the head so the file loops with no click."""
    tail = int(TAIL_SEC * SR)
    body = stereo[:N - tail].copy()
    fade = np.linspace(0, 1, tail)[:, None]
    body[:tail] = body[:tail] * fade + stereo[N - tail:] * (1 - fade)
    return body


def main():
    mix = wind() + leaves() + pad() + birds() + drips()
    mix = make_loop(mix)
    mix = np.tanh(mix * 1.4) / 1.4
    mix = mix / np.max(np.abs(mix)) * 0.8
    pcm = (mix * 32767).astype(np.int16)

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "forest.wav")
        wavfile.write(wav, SR, pcm)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav,
                        "-c:a", "libvorbis", "-q:a", "4", OUT], check=True)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
