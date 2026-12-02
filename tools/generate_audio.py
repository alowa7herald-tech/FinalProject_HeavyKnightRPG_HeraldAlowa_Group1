#!/usr/bin/env python3
"""Generates the Heavy Knight RPG menu music and UI sounds.

Everything is synthesised from scratch (no samples), so the audio is original
and free of licensing problems. Requires numpy, scipy and ffmpeg.

    python3 tools/generate_audio.py

Output:
    assets/audio/music/main_menu_theme.ogg   (seamless loop, ~58 s)
    assets/audio/sfx/ui_hover.wav
    assets/audio/sfx/ui_confirm.wav

Tweak BPM / CHORDS / MELODY below to change the tune.
"""
import os
import subprocess
import numpy as np
from scipy.io import wavfile
from scipy.signal import lfilter

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MUSIC_DIR = os.path.join(ROOT, "assets", "audio", "music")
SFX_DIR = os.path.join(ROOT, "assets", "audio", "sfx")
os.makedirs(MUSIC_DIR, exist_ok=True)
os.makedirs(SFX_DIR, exist_ok=True)

rng = np.random.default_rng(7)

# ---------------------------------------------------------------------------
# Tune definition
# ---------------------------------------------------------------------------
BPM = 66.0
BEAT = 60.0 / BPM
BEATS_PER_BAR = 4
BARS = 16
TOTAL_BEATS = BARS * BEATS_PER_BAR           # 64
LOOP_SEC = TOTAL_BEATS * BEAT
N = int(round(LOOP_SEC * SR))


def midi(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


# One chord per two bars: (bass root, [pad notes])  -- D minor, dark and heroic
CHORDS = [
    (38, [50, 53, 57, 62]),   # Dm
    (34, [46, 50, 53, 58]),   # Bb
    (43, [43, 46, 50, 55]),   # Gm
    (33, [45, 49, 52, 57]),   # A
    (38, [50, 53, 57, 62]),   # Dm
    (41, [45, 48, 53, 57]),   # F
    (36, [48, 52, 55, 60]),   # C
    (33, [45, 49, 52, 57]),   # A
]

# (start beat, midi note, length in beats)
MELODY = [
    (0, 69, 3), (3, 72, 1), (4, 74, 2), (6, 72, 1), (7, 69, 1),
    (8, 70, 3), (11, 69, 1), (12, 65, 4),
    (16, 67, 2), (18, 70, 2), (20, 74, 3), (23, 72, 1),
    (24, 73, 3), (27, 71, 1), (28, 69, 4),
    (32, 74, 3), (35, 76, 1), (36, 77, 3), (39, 76, 1),
    (40, 72, 3), (43, 74, 1), (44, 72, 4),
    (48, 76, 3), (51, 74, 1), (52, 72, 2), (54, 67, 2),
    (56, 73, 2), (58, 76, 2), (60, 74, 2), (62, 73, 2),
]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def add_wrap(buf, start_sec, sig, pan=0.5):
    """Mix a mono signal into the stereo loop buffer, wrapping past the end."""
    start = int(round(start_sec * SR)) % N
    n = len(sig)
    left = sig * (1.0 - pan) * 1.4142 * 0.7071
    right = sig * pan * 1.4142 * 0.7071
    idx = (start + np.arange(n)) % N
    np.add.at(buf[0], idx, left)
    np.add.at(buf[1], idx, right)


def adsr(n, attack, release, sustain_until=None):
    t = np.arange(n) / SR
    dur = n / SR
    env = np.ones(n)
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    env *= a * a * (3 - 2 * a)
    r = np.clip((dur - t) / max(release, 1e-4), 0, 1)
    env *= r * r * (3 - 2 * r)
    return env


def saw_stack(freq, dur, cents, rolloff, nharm=14):
    n = int(dur * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    f = freq * 2.0 ** (cents / 1200.0)
    for h in range(1, nharm + 1):
        if f * h > 9000:
            break
        sig += np.sin(2 * np.pi * f * h * t + h * 0.7) / (h ** rolloff)
    return sig


def pluck(freq, dur, bright=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for h in range(1, 9):
        if freq * h > 12000:
            break
        decay = 1.3 + h * 1.5 / bright
        sig += np.sin(2 * np.pi * freq * h * t) / h * np.exp(-t * decay)
    sig *= np.clip(t / 0.004, 0, 1)
    return sig


def flute(freq, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    vib_depth = np.clip((t - 0.35) / 0.6, 0, 1) * 0.0035
    vib = np.sin(2 * np.pi * 5.0 * t) * vib_depth
    phase = 2 * np.pi * np.cumsum(freq * (1.0 + vib)) / SR
    sig = np.sin(phase) + 0.38 * np.sin(2 * phase) + 0.14 * np.sin(3 * phase) + 0.05 * np.sin(4 * phase)
    breath = lfilter([0.08], [1, -0.92], rng.standard_normal(n))
    sig = sig + breath * 0.5
    return sig * adsr(n, 0.12, min(0.7, dur * 0.45))


def timpani(strength=1.0):
    n = int(2.2 * SR)
    t = np.arange(n) / SR
    f = 52 + 38 * np.exp(-t * 14)
    phase = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(phase) * np.exp(-t * 2.4)
    body += 0.35 * np.sin(phase * 1.5) * np.exp(-t * 4.0)
    thump = lfilter([0.15], [1, -0.85], rng.standard_normal(n)) * np.exp(-t * 40)
    return (body + thump * 0.6) * strength


# ---------------------------------------------------------------------------
# Compose
# ---------------------------------------------------------------------------
buf = np.zeros((2, N))

# Constant drone, frequencies snapped to whole cycles per loop => seamless.
t_loop = np.arange(N) / SR
for base in (midi(26), midi(33)):               # D1 and A1 .. then octave up
    for mult, amp in ((2, 0.55), (4, 0.22), (6, 0.08)):
        f = round(base * mult * LOOP_SEC) / LOOP_SEC
        lfo = 0.75 + 0.25 * np.sin(2 * np.pi * 2 * t_loop / LOOP_SEC + base)
        s = np.sin(2 * np.pi * f * t_loop) * amp * lfo * 0.18
        buf[0] += s
        buf[1] += s

for ci, (bass, pad) in enumerate(CHORDS):
    start = ci * 2 * BEATS_PER_BAR * BEAT
    dur = 2 * BEATS_PER_BAR * BEAT + 2.6      # let the release overlap the next chord

    # String pad, slightly wider on each side.
    for note in pad:
        f = midi(note)
        left = saw_stack(f, dur, -9, 1.5) + saw_stack(f, dur, 0, 1.5) * 0.7
        right = saw_stack(f, dur, +9, 1.5) + saw_stack(f, dur, 0, 1.5) * 0.7
        env = adsr(len(left), 2.0, 2.4)
        add_wrap(buf, start, left * env * 0.030, pan=0.15)
        add_wrap(buf, start, right * env * 0.030, pan=0.85)

    # Bowed bass.
    b = saw_stack(midi(bass), dur, 0, 2.2, nharm=8)
    add_wrap(buf, start, b * adsr(len(b), 0.9, 2.2) * 0.075, pan=0.5)

    # Harp arpeggio: eight notes per bar, quiet.
    shape = [0, 1, 2, 3, 2, 1, 2, 1]
    for bar in range(2):
        for k, idx in enumerate(shape):
            note = pad[idx] + 12
            tt = start + (bar * BEATS_PER_BAR + k * 0.5) * BEAT
            p = pluck(midi(note), 2.4, bright=1.2)
            pan = 0.35 + 0.3 * ((k % 4) / 3.0)
            amp = 0.050 if k % 2 == 0 else 0.034
            add_wrap(buf, tt, p * amp, pan=pan)

# Melody (breathy flute, doubled very softly by a low pluck).
for beat, note, length in MELODY:
    tt = beat * BEAT
    d = length * BEAT + 0.5
    add_wrap(buf, tt, flute(midi(note), d) * 0.075, pan=0.58)
    add_wrap(buf, tt, pluck(midi(note - 12), 2.0) * 0.045, pan=0.45)

# War drums: heavy hit every two bars, soft answer on beat 3 of odd bars.
for bar in range(BARS):
    base_t = bar * BEATS_PER_BAR * BEAT
    if bar % 2 == 0:
        add_wrap(buf, base_t, timpani(0.30), pan=0.5)
    else:
        add_wrap(buf, base_t + 2 * BEAT, timpani(0.14), pan=0.5)
    if bar % 4 == 3:
        add_wrap(buf, base_t + 3 * BEAT, timpani(0.10), pan=0.5)
        add_wrap(buf, base_t + 3.5 * BEAT, timpani(0.10), pan=0.5)

# ---------------------------------------------------------------------------
# Hall reverb (circular, so the loop stays seamless)
# ---------------------------------------------------------------------------
ir_len = int(3.4 * SR)
tt = np.arange(ir_len) / SR
wet = np.zeros_like(buf)
for ch in range(2):
    noise = rng.standard_normal(ir_len)
    noise = lfilter([0.35], [1, -0.65], noise)        # darken
    ir = noise * np.exp(-tt * (6.9 / 3.2))             # ~3.2 s RT60
    ir[: int(0.012 * SR)] *= np.linspace(0, 1, int(0.012 * SR))
    ir /= np.sqrt(np.sum(ir ** 2))
    spec = np.fft.rfft(buf[ch]) * np.fft.rfft(ir, n=N)
    wet[ch] = np.fft.irfft(spec, n=N)

mix = buf * 0.65 + wet * 0.55

# Soft saturation + normalise.
mix = np.tanh(mix * 1.4) / 1.4
peak = np.max(np.abs(mix))
mix = mix / peak * 0.34   # quiet background level (~ -20 LUFS)

pcm = (mix.T * 32767).astype(np.int16)
wav_path = "/tmp/main_menu_theme.wav"
wavfile.write(wav_path, SR, pcm)
ogg_path = os.path.join(MUSIC_DIR, "main_menu_theme.ogg")
subprocess.run(
    ["ffmpeg", "-y", "-loglevel", "error", "-i", wav_path,
     "-c:a", "libvorbis", "-q:a", "4", ogg_path],
    check=True,
)
print("music:", ogg_path, f"{LOOP_SEC:.2f}s")


# ---------------------------------------------------------------------------
# UI sounds
# ---------------------------------------------------------------------------
def save_sfx(name, sig):
    sig = sig / max(np.max(np.abs(sig)), 1e-6) * 0.8
    wavfile.write(os.path.join(SFX_DIR, name), SR, (sig * 32767).astype(np.int16))
    print("sfx:", name)


# Hover: a very short soft tick.
n = int(0.09 * SR)
t = np.arange(n) / SR
hover = np.sin(2 * np.pi * 620 * t) * np.exp(-t * 55)
hover += 0.5 * np.sin(2 * np.pi * 1240 * t) * np.exp(-t * 80)
hover += lfilter([0.25], [1, -0.75], rng.standard_normal(n)) * np.exp(-t * 120) * 0.25
hover *= np.clip(t / 0.003, 0, 1)
save_sfx("ui_hover.wav", hover * 0.6)

# Confirm: stone thud with a metallic ring.
n = int(0.7 * SR)
t = np.arange(n) / SR
thud = np.sin(2 * np.pi * (95 + 60 * np.exp(-t * 30)) * t) * np.exp(-t * 9)
ring = sum(np.sin(2 * np.pi * f * t) * a * np.exp(-t * d)
           for f, a, d in ((523, 0.35, 7), (784, 0.25, 9), (1175, 0.15, 12)))
grit = lfilter([0.3], [1, -0.7], rng.standard_normal(n)) * np.exp(-t * 60) * 0.4
confirm = thud + ring + grit
confirm *= np.clip(t / 0.002, 0, 1)
save_sfx("ui_confirm.wav", confirm)
