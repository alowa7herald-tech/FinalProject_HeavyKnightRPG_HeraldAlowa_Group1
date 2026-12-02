#!/usr/bin/env python3
"""Generates the cinematic rain/thunder track and the awakening sound effects.

Everything is synthesised from scratch (no samples). Requires numpy, scipy
and ffmpeg.

    python3 tools/generate_scene_audio.py

Output:
    assets/audio/music/cinematic_rain_thunder.ogg (~18.1 s, synced to cinematic.ogv)
    assets/audio/sfx/awakening_charge.ogg    (choir swell + rising harp sparkles)
    assets/audio/sfx/awakening_warning.wav   (magic backfiring: falling chimes + shatter)
    assets/audio/sfx/awakening_reveal.wav    (harp glissando, golden choir chord, sparkle shower)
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
rng = np.random.default_rng(11)

CINEMATIC_SEC = 18.1


def midi(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def tvec(sec):
    return np.arange(int(sec * SR)) / SR


def smooth_env(n, attack, release):
    t = np.arange(n) / SR
    dur = n / SR
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    r = np.clip((dur - t) / max(release, 1e-4), 0, 1)
    return a * a * (3 - 2 * a) * r * r * (3 - 2 * r)


def pad_voice(freq, sec, detune=7):
    t = tvec(sec)
    sig = np.zeros_like(t)
    for cents in (-detune, 0, detune):
        f = freq * 2 ** (cents / 1200)
        for h in range(1, 10):
            if f * h > 7000:
                break
            sig += np.sin(2 * np.pi * f * h * t + h) / h ** 1.6
    return sig


def timpani(strength=1.0, sec=2.4):
    t = tvec(sec)
    f = 50 + 40 * np.exp(-t * 14)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 2.2) + 0.35 * np.sin(ph * 1.5) * np.exp(-t * 4)
    thump = lfilter([0.15], [1, -0.85], rng.standard_normal(len(t))) * np.exp(-t * 40)
    return (body + thump * 0.6) * strength


def bell(freq, sec=3.0, amp=1.0):
    t = tvec(sec)
    sig = np.zeros_like(t)
    for ratio, a, d in ((1, 1.0, 1.2), (2.01, 0.5, 1.8), (2.76, 0.35, 2.4), (4.07, 0.2, 3.2)):
        sig += np.sin(2 * np.pi * freq * ratio * t) * a * np.exp(-t * d)
    sig *= np.clip(t / 0.003, 0, 1)
    return sig * amp


def reverb(sig2, rt60=3.0, mix=0.45):
    n = sig2.shape[1]
    ir_len = int(rt60 * 1.1 * SR)
    tt = np.arange(ir_len) / SR
    out = np.zeros_like(sig2)
    for ch in range(2):
        noise = lfilter([0.35], [1, -0.65], rng.standard_normal(ir_len))
        ir = noise * np.exp(-tt * (6.9 / rt60))
        ir[: int(0.01 * SR)] *= np.linspace(0, 1, int(0.01 * SR))
        ir /= np.sqrt(np.sum(ir ** 2))
        size = n + ir_len
        wet = np.fft.irfft(np.fft.rfft(sig2[ch], size) * np.fft.rfft(ir, size), size)[:n]
        out[ch] = wet
    return sig2 * (1 - mix * 0.5) + out * mix


def put(buf, start_sec, sig, pan=0.5):
    s = int(start_sec * SR)
    if s >= buf.shape[1]:
        return
    e = min(s + len(sig), buf.shape[1])
    seg = sig[: e - s]
    buf[0, s:e] += seg * (1 - pan) * 1.4142 * 0.7071
    buf[1, s:e] += seg * pan * 1.4142 * 0.7071


def to_ogg(stereo, path, peak=0.7):
    stereo = np.tanh(stereo * 1.3) / 1.3
    stereo = stereo / max(np.max(np.abs(stereo)), 1e-6) * peak
    wav = "/tmp/_tmp_scene.wav"
    wavfile.write(wav, SR, (stereo.T * 32767).astype(np.int16))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav,
                    "-c:a", "libvorbis", "-q:a", "4", path], check=True)
    print("wrote", path)


def to_wav(stereo, path, peak=0.8):
    stereo = np.tanh(stereo * 1.2) / 1.2
    stereo = stereo / max(np.max(np.abs(stereo)), 1e-6) * peak
    wavfile.write(path, SR, (stereo.T * 32767).astype(np.int16))
    print("wrote", path)


# ---------------------------------------------------------------------------
# Cinematic soundscape: rain + thunder, timed to cinematic.ogv (30 fps).
#
# Sync points measured from the video's frames:
#    0.60-2.80  sky glow swells and fades            -> distant rolling thunder
#    3.10       first lightning flash (to 3.23)      -> sharp crack
#    3.37       second flash (to 3.53)               -> smaller crack
#    5.00-7.78  clouds slowly brighten               -> wind/rumble building
#    7.80-7.87  big lightning strike                 -> huge crack + long roll
#   13.47       hard cut to the pair under umbrella  -> rain turns to close patter
# ---------------------------------------------------------------------------
FLASH_1 = 3.10
FLASH_2 = 3.37
STRIKE = 7.82
UMBRELLA_CUT = 13.47


def onepole(x, fc):
    a = 1.0 - np.exp(-2 * np.pi * fc / SR)
    return lfilter([a], [1, -(1 - a)], x)


def unit(x):
    return x / (np.std(x) + 1e-9)


def noise(n):
    return rng.standard_normal(n)


def thunder(sec, power=1.0, crack=1.0, distant=False):
    """Stereo thunder. crack>0 adds the sharp lightning crack at t=0."""
    n = int(sec * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n))

    # Slow random swells make the rumble roll instead of just decaying.
    mod = unit(onepole(noise(n), 1.6))
    env = np.exp(-t / (sec * 0.33))
    for _ in range(int(rng.integers(3, 6))):
        c = rng.uniform(0.25, 0.75) * sec
        w = rng.uniform(0.2, 0.5)
        env = env + rng.uniform(0.25, 0.7) * np.exp(-((t - c) / w) ** 2) * np.exp(-t / (sec * 0.5))
    env = env * np.clip(1 + 0.55 * mod, 0.15, None)
    attack = 0.45 if distant else 0.02
    env *= np.clip(t / attack, 0, 1) ** 1.5
    env *= np.clip((sec - t) / (sec * 0.2), 0, 1)

    w1 = np.exp(-t / (0.5 if distant else 0.9))           # mid growl fades first
    w2 = np.exp(-t / 2.2)
    for ch in range(2):
        x = noise(n)
        body = (w1 * unit(onepole(x, 700)) * (0.35 if distant else 0.9)
                + w2 * unit(onepole(x, 220)) * 1.0
                + unit(onepole(x, 70)) * 1.2)
        out[ch] = body * env

    if crack > 0:
        f = 36 + 50 * np.exp(-t * 9)
        boom = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 2.6)
        for ch in range(2):
            x = noise(n)
            hi = unit(x - onepole(x, 2200))
            mid = unit(onepole(x, 4500) - onepole(x, 350))
            snap = hi * np.exp(-t / 0.045) + 0.55 * mid * np.exp(-t / 0.22)
            clicks = (rng.random(n) < 0.0018 * np.exp(-t * 3)).astype(float)
            clicks = lfilter([1], [1, -0.55], clicks * rng.exponential(1, n))
            out[ch] = out[ch] * 0.9 + (snap * 1.6 + clicks * 1.2) * crack \
                + boom * 1.1 * crack
        out *= np.clip(t / 0.003, 0, 1)

    out = out / (np.max(np.abs(out)) + 1e-9) * power
    return out


def lay(buf, start, sig):
    s = int(start * SR)
    e = min(s + sig.shape[1], buf.shape[1])
    buf[:, s:e] += sig[:, : e - s]


N = int(CINEMATIC_SEC * SR)
t = tvec(CINEMATIC_SEC)

# ---- Rain ----------------------------------------------------------------
def rain_level(times):
    # Light-moderate at first, building toward the strike, downpour after it.
    return np.interp(times, [0, 3, 7.8, 8.6, 13.4, 13.5, 17.0, 18.1],
                     [0.62, 0.78, 0.92, 1.12, 1.05, 0.80, 0.78, 0.70])


R = rain_level(t)
rain = np.zeros((2, N))
for ch in range(2):
    x = noise(N)
    hiss = unit(onepole(x - onepole(x, 1400), 9500))
    wash = unit(onepole(noise(N), 520) - onepole(noise(N), 110))
    # Individual drops: random impulses through two small resonators.
    dens = 900 + 1800 * R
    imp = (rng.random(N) < dens / SR) * np.minimum(rng.exponential(1.0, N), 2.5)
    drops = unit(lfilter([1], [1, -2 * 0.985 * np.cos(2 * np.pi * 2600 / SR), 0.985 ** 2], imp))
    drops2 = unit(lfilter([1], [1, -2 * 0.98 * np.cos(2 * np.pi * 1100 / SR), 0.98 ** 2], imp))
    rain[ch] = R * (hiss * 0.060 + drops * 0.030 + drops2 * 0.022) + (0.7 + 0.4 * R) * wash * 0.028

# Close, umbrella-fabric patter after the hard cut (rain stays, but nearer).
umb_mask = np.clip((t - UMBRELLA_CUT) / 0.03, 0, 1)
for ch in range(2):
    imp = (rng.random(N) < 420 / SR) * np.minimum(rng.exponential(1.0, N), 2.0)
    fabric = unit(lfilter([1], [1, -2 * 0.992 * np.cos(2 * np.pi * 420 / SR), 0.992 ** 2], imp))
    tap = unit(lfilter([1], [1, -2 * 0.97 * np.cos(2 * np.pi * 1500 / SR), 0.97 ** 2], imp))
    rain[ch] += umb_mask * (fabric * 0.075 + tap * 0.030)
# Wide-shot rain sound steps down at the cut.
rain *= (1.0 - 0.18 * umb_mask)

# Wind that builds toward the strike, relaxing afterwards.
wind_env = np.interp(t, [0, 3.5, 5.0, 7.78, 7.9, 10, 13.4, 18.1],
                     [0.25, 0.35, 0.5, 1.0, 0.55, 0.40, 0.30, 0.25])
for ch in range(2):
    gust = np.clip(1 + 0.7 * unit(onepole(noise(N), 0.45)), 0.1, None)
    rain[ch] += unit(onepole(noise(N), 380) - onepole(noise(N), 60)) * gust * wind_env * 0.040

# ---- Thunder ---------------------------------------------------------------
th = np.zeros((2, N))
lay(th, 0.60, thunder(2.7, 0.22, crack=0.0, distant=True))       # sky-glow rumble
lay(th, FLASH_1 + 0.02, thunder(4.4, 0.80, crack=1.0))           # first flash
lay(th, FLASH_2 + 0.02, thunder(3.2, 0.58, crack=0.75))          # second flash
# Slow low swell through the brightening clouds, ending right at the strike.
swell_n = int((STRIKE - 5.0) * SR)
ramp = np.linspace(0, 1, swell_n) ** 2.2
swell = np.zeros((2, swell_n))
for ch in range(2):
    swell[ch] = unit(onepole(noise(swell_n), 90)) * ramp * 0.20
lay(th, 5.0, swell)
big = thunder(6.2, 1.0, crack=1.35)
lay(th, STRIKE + 0.02, big)
# The cut to the close-up pulls the (now faint) thunder back.
th *= (1.0 - 0.7 * np.clip((t - (UMBRELLA_CUT - 0.05)) / 0.15, 0, 1))
lay(th, 15.7, thunder(2.2, 0.14, crack=0.0, distant=True))       # faint, far away

th = reverb(th, rt60=2.4, mix=0.30)

mix = rain + th * 0.95
mix *= np.clip(t / 0.4, 0, 1) * np.clip((CINEMATIC_SEC - t) / 0.9, 0, 1)
to_ogg(mix, os.path.join(MUSIC_DIR, "cinematic_rain_thunder.ogg"), peak=0.8)


# ---------------------------------------------------------------------------
# Awakening SFX (magical: choir, celesta, harp glissandi, sparkles)
# ---------------------------------------------------------------------------
PENTA = [0, 2, 4, 7, 9]   # major pentatonic degrees


def penta_note(base, k):
    """k-th note of a major pentatonic scale starting at midi `base`."""
    return base + 12 * (k // 5) + PENTA[k % 5]


def celesta(freq, sec=1.6, amp=1.0, detune=0.0):
    t = tvec(sec)
    f = freq * 2 ** (detune / 1200)
    sig = np.zeros_like(t)
    for ratio, a, d in ((1, 1.0, 3.0), (2, 0.45, 4.5), (3, 0.2, 6.0), (5.4, 0.12, 9.0)):
        sig += np.sin(2 * np.pi * f * ratio * t) * a * np.exp(-t * d)
    sig *= np.clip(t / 0.002, 0, 1)
    return sig * amp


def choir(freq, sec, vib=5.2):
    """Vowel-like 'aah' voice: harmonic stack shaped by formants."""
    t = tvec(sec)
    vib_amt = np.clip((t - 0.3) / 0.8, 0, 1) * 0.004
    ph = 2 * np.pi * np.cumsum(freq * (1 + vib_amt * np.sin(2 * np.pi * vib * t))) / SR
    sig = np.zeros_like(t)
    for h in range(1, 30):
        if freq * h > 5500:
            break
        g = 0.0
        for fc, bw, a in ((800, 140, 1.0), (1150, 160, 0.6), (2900, 300, 0.25)):
            g += a * np.exp(-((freq * h - fc) / bw) ** 2)
        sig += np.sin(ph * h) * (g + 0.04 / h)
    breath = lfilter([0.1], [1, -0.9], rng.standard_normal(len(t))) * 0.03
    return sig + breath


def twinkles(buf, t0, t1, density_fn, base, span, amp, pan_spread=0.4):
    """Random high sparkle pings. density_fn(time) -> pings per second."""
    tt = t0
    while tt < t1:
        d = max(density_fn(tt), 0.5)
        tt += rng.exponential(1.0 / d)
        if tt >= t1:
            break
        m = penta_note(base, int(rng.integers(0, span)))
        a = amp * (0.5 + 0.5 * rng.random())
        put(buf, tt, celesta(midi(m), 1.2, a), pan=0.5 + (rng.random() - 0.5) * pan_spread * 2)


def hiss(sec, bright=0.9):
    """Bright airy noise (high-passed)."""
    n = int(sec * SR)
    x = rng.standard_normal(n)
    return lfilter([1, -bright], [1], x) * 0.4


# 1) Ritual charge: choir swell + accelerating harp sparkles (~7 s, then tail).
dur = 8.0
n = int(dur * SR)
t = tvec(dur)
buf = np.zeros((2, n))
RITUAL = 6.4

for j, m in enumerate((50, 57, 62, 66, 69)):            # Dsus-ish D major add voices
    v = choir(midi(m), RITUAL + 1.4) * smooth_env(int((RITUAL + 1.4) * SR), 3.0, 1.4)
    put(buf, 0.0, v * 0.030, pan=0.2 + 0.15 * j)

# Rising, accelerating harp/celesta arpeggio climbing three octaves.
tt, k = 0.4, 0
while tt < RITUAL:
    prog = tt / RITUAL
    put(buf, tt, celesta(midi(penta_note(62, k)), 1.6, 0.05 + 0.10 * prog),
        pan=0.3 + 0.4 * ((k % 7) / 6.0))
    k += 1
    tt += 0.32 - 0.26 * prog ** 0.8
twinkles(buf, 1.0, RITUAL, lambda x: 3 + 22 * (x / RITUAL) ** 2, 84, 10, 0.05)

# Airy swell + soft rising sub-tone.
air = hiss(dur) * (np.clip(t / RITUAL, 0, 1) ** 2.2) * smooth_env(n, 0.2, 1.2)
put(buf, 0.0, air * 0.20, pan=0.5)
sub = np.sin(2 * np.pi * np.cumsum(73.4 * (1 + 0.5 * np.clip(t / RITUAL, 0, 1))) / SR)
put(buf, 0.0, sub * np.clip(t / RITUAL, 0, 1) * 0.10 * smooth_env(n, 1.0, 1.2), pan=0.5)

buf = reverb(buf, rt60=3.2, mix=0.5)
to_ogg(buf, os.path.join(SFX_DIR, "awakening_charge.ogg"), peak=0.7)

# 2) Warning: magic backfires - falling out-of-tune chimes, dissonant choir, shatter.
dur = 2.8
n = int(dur * SR)
t = tvec(dur)
buf = np.zeros((2, n))
for j, m in enumerate((88, 86, 84, 82, 79, 77, 74, 71, 68, 65, 62)):
    put(buf, 0.04 + 0.085 * j, celesta(midi(m), 1.4, 0.16, detune=-35 + 12 * j),
        pan=0.35 + 0.3 * (j % 2))
for m in (62, 63):                                         # minor second cluster
    v = choir(midi(m), 2.4, vib=7.0)
    trem = 0.6 + 0.4 * np.sin(2 * np.pi * 8 * tvec(2.4))
    put(buf, 0.0, v * trem * smooth_env(len(v), 0.12, 1.3) * 0.040, pan=0.5)
crack_t = 0.35
shatter = hiss(0.9, 0.97) * np.exp(-tvec(0.9) * 6) * np.clip(tvec(0.9) / 0.002, 0, 1)
put(buf, crack_t, shatter * 0.6, pan=0.5)
for i in range(14):                                       # falling glass shards
    put(buf, crack_t + rng.random() * 0.8,
        celesta(midi(penta_note(84, int(rng.integers(0, 8)))), 0.6, 0.07), pan=rng.random())
rumble = np.sin(2 * np.pi * 46 * t) * np.exp(-t * 1.6)
put(buf, 0.0, rumble * 0.45, pan=0.5)
buf = reverb(buf, rt60=2.0, mix=0.35)
to_wav(buf, os.path.join(SFX_DIR, "awakening_warning.wav"), peak=0.8)

# 3) Reveal: rising harp glissando, golden choir chord, bell cascade, sparkle shower.
dur = 6.0
n = int(dur * SR)
t = tvec(dur)
buf = np.zeros((2, n))
HIT = 0.85
for i in range(34):                                       # glissando up into the hit
    m = penta_note(55, i)
    put(buf, i * (HIT - 0.1) / 34, celesta(midi(m), 1.4, 0.05 + 0.10 * i / 34),
        pan=0.2 + 0.6 * (i / 34))
put(buf, 0.0, hiss(HIT + 0.1) * np.clip(tvec(HIT + 0.1) / HIT, 0, 1) ** 2 * 0.40, pan=0.5)

put(buf, HIT, timpani(0.55, 3.0), pan=0.5)
for j, m in enumerate((50, 57, 62, 66, 69, 74)):         # radiant D major choir
    v = choir(midi(m), 4.6) * smooth_env(int(4.6 * SR), 0.15, 2.8)
    put(buf, HIT, v * 0.060, pan=0.15 + 0.14 * j)
for j, m in enumerate((74, 78, 81, 86, 90, 93)):         # bell cascade
    put(buf, HIT + 0.05 * j, bell(midi(m), 3.5, 0.20), pan=0.2 + 0.12 * j)
put(buf, HIT, hiss(1.8, 0.95) * np.exp(-tvec(1.8) * 2.2) * 0.35, pan=0.5)
twinkles(buf, HIT, 5.2, lambda x: 40 * np.exp(-(x - HIT) * 0.9) + 3, 84, 10, 0.07, 0.45)
buf = reverb(buf, rt60=3.6, mix=0.5)
to_wav(buf, os.path.join(SFX_DIR, "awakening_reveal.wav"), peak=0.85)
