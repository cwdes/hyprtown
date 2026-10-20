"""The synthetic treatment that turns a natural text-to-speech voice into an agent's voice (DECISIONS 97).

The direction: a robotic voice mixed with a human one, like a film robot's (Sonny in I, Robot): clearly
understandable English but uncanny, obviously not a real biological human. So intelligibility comes first, and
every stage is small: the base voice stays a clear human voice, and the treatment makes it a little too even, a
little too clean and faintly metallic. No vocoder, no Dalek ring.

The stages, in order, each set by one entry of `data/voices.json` ("treatment"), each skipped at its neutral value:

    pitch      a whole-voice pitch ratio (1.0 none), by pitch-synchronous overlap-add (PSOLA), formants kept
    flatten    0..1: how far each moment's pitch is drawn toward the phrase's median (0 natural prosody)
    quantize   0..1: how far the pitch is pulled onto a semitone grid (the faintly "tuned" quality)
    formant    the vocal tract's size: a warp of the spectral envelope (>1 smaller and brighter, <1 larger)
    ring       {"hz", "mix"}: a faint ring-modulated copy blended in (a metallic flutter)
    comb       {"ms", "feedback", "mix"}: a short resonant comb (a hollow, tubular ring)
    sheen      dB of high shelf above about 5 kHz, plus a touch of soft saturation in that band
    band       {"low", "high"} Hz: the band the voice is limited to
    reverb     {"mix", "ms"}: a short, clean room (early reflections and a little diffusion)

Plain numpy, so it runs wherever the server does; about 30 ms of CPU per second of speech.
"""
from __future__ import annotations

import numpy as np

# The analysis: 40 ms windows every 5 ms, pitch between 60 and 420 Hz.
F0_MIN = 60.0
F0_MAX = 420.0


def treat(audio: np.ndarray, rate: int, params: dict | None) -> np.ndarray:
    """`audio` (float, mono, -1..1) with the treatment in `params`; the result is the same length, float32."""
    x = np.asarray(audio, dtype=np.float64).ravel()
    if x.size == 0 or not params:
        return x.astype(np.float32)
    params = dict(params)
    pitch = float(params.get("pitch", 1.0))
    flatten = float(params.get("flatten", 0.0))
    quantize = float(params.get("quantize", 0.0))
    if abs(pitch - 1.0) > 1e-3 or flatten > 0 or quantize > 0:
        x = repitch(x, rate, ratio=pitch, flatten=flatten, quantize=quantize)
    formant = float(params.get("formant", 1.0))
    if abs(formant - 1.0) > 1e-3:
        x = warp_formants(x, rate, formant)
    ring = params.get("ring") or {}
    if ring.get("mix", 0) > 0:
        t = np.arange(x.size) / rate
        x = x * (1.0 - ring["mix"]) + x * np.sin(2 * np.pi * float(ring.get("hz", 80.0)) * t) * ring["mix"]
    comb_ = params.get("comb") or {}
    if comb_.get("mix", 0) > 0:
        x = comb(x, rate, float(comb_.get("ms", 4.0)), float(comb_.get("feedback", 0.3)), float(comb_["mix"]))
    sheen = float(params.get("sheen", 0.0))
    if sheen > 0:
        x = add_sheen(x, rate, sheen)
    band = params.get("band") or {}
    if band:
        x = band_limit(x, rate, float(band.get("low", 0.0)), float(band.get("high", rate / 2)))
    reverb = params.get("reverb") or {}
    if reverb.get("mix", 0) > 0:
        x = room(x, rate, float(reverb["mix"]), float(reverb.get("ms", 160.0)))
    return normalise(x).astype(np.float32)


def normalise(x: np.ndarray, peak: float = 0.89) -> np.ndarray:
    top = float(np.max(np.abs(x))) if x.size else 0.0
    return x * (peak / top) if top > 1e-6 else x


# ---- pitch -----------------------------------------------------------------------------------------------------


def _frames(x: np.ndarray, size: int, hop: int) -> np.ndarray:
    count = 1 + max(0, (x.size - size) // hop)
    padded = np.pad(x, (0, max(0, size + (count - 1) * hop - x.size)))
    index = np.arange(size)[None, :] + hop * np.arange(count)[:, None]
    return padded[index]


def track_pitch(x: np.ndarray, rate: int, hop: int | None = None) -> tuple[np.ndarray, int]:
    """The pitch every `hop` samples (Hz; 0 where unvoiced), by normalised autocorrelation, and the hop."""
    hop = hop or int(rate * 0.005)
    size = int(rate * 0.04)
    frames = _frames(np.pad(x, (size // 2, size // 2)), size, hop)
    frames = frames - frames.mean(axis=1, keepdims=True)
    energy = np.sum(frames ** 2, axis=1)
    n = 1 << int(np.ceil(np.log2(2 * size)))
    spectrum = np.fft.rfft(frames * np.hanning(size)[None, :], n=n, axis=1)
    corr = np.fft.irfft(np.abs(spectrum) ** 2, n=n, axis=1)[:, :size]
    lo, hi = int(rate / F0_MAX), min(int(rate / F0_MIN), size - 2)
    window_corr = np.fft.irfft(np.abs(np.fft.rfft(np.hanning(size), n=n)) ** 2, n=n)[:size]
    norm = corr / np.maximum(corr[:, :1], 1e-12) / np.maximum(window_corr / window_corr[0], 1e-3)[None, :]
    span = norm[:, lo:hi]
    best = np.max(span, axis=1)
    # The shortest lag that is a local peak nearly as high as the best: a steady voice correlates as well at two
    # periods as at one, and the window's correction would otherwise favour the octave below.
    inner = np.zeros_like(span, dtype=bool)
    inner[:, 1:-1] = (span[:, 1:-1] >= span[:, :-2]) & (span[:, 1:-1] >= span[:, 2:])
    near = inner & (span >= 0.9 * best[:, None])
    lag = lo + np.where(np.any(near, axis=1), np.argmax(near, axis=1), np.argmax(span, axis=1))
    peak = norm[np.arange(lag.size), lag]
    # Parabolic refinement of the peak.
    left = norm[np.arange(lag.size), np.clip(lag - 1, 0, size - 1)]
    right = norm[np.arange(lag.size), np.clip(lag + 1, 0, size - 1)]
    shift = 0.5 * (left - right) / np.where(np.abs(left - 2 * peak + right) > 1e-9, left - 2 * peak + right, 1e-9)
    f0 = rate / (lag + np.clip(shift, -0.5, 0.5))
    loud = energy > max(1e-9, 10 ** (-45 / 10) * float(np.max(energy) if energy.size else 0))
    voiced = (peak > 0.55) & loud
    f0 = np.where(voiced, f0, 0.0)
    # A median of five frames removes single-frame octave slips and voicing blips.
    if f0.size >= 5:
        stacked = np.stack([np.roll(f0, k) for k in (-2, -1, 0, 1, 2)])
        med = np.median(stacked, axis=0)
        f0 = np.where((f0 > 0) & (np.abs(f0 - med) > 0.2 * med) & (med > 0), med, f0)
        voiced_count = np.sum(stacked > 0, axis=0)
        f0 = np.where(voiced_count >= 3, f0, 0.0)
    return f0, hop


def target_pitch(f0: np.ndarray, ratio: float, flatten: float, quantize: float) -> np.ndarray:
    """The pitch each voiced frame is moved to: scaled, drawn toward the median, pulled onto semitones."""
    voiced = f0 > 0
    if not np.any(voiced):
        return f0.copy()
    cents = np.zeros_like(f0)
    cents[voiced] = 1200 * np.log2(f0[voiced])
    centre = float(np.median(cents[voiced]))
    moved = centre + (cents - centre) * (1.0 - np.clip(flatten, 0, 1))
    moved += 1200 * np.log2(max(ratio, 1e-3))
    if quantize > 0:
        grid = np.round((moved - 1200 * np.log2(440.0)) / 100.0) * 100.0 + 1200 * np.log2(440.0)
        moved = moved + (grid - moved) * np.clip(quantize, 0, 1)
    out = np.zeros_like(f0)
    out[voiced] = 2 ** (moved[voiced] / 1200)
    return out


def _marks(x: np.ndarray, rate: int, f0: np.ndarray, hop: int) -> np.ndarray:
    """Pitch marks: one per period through voiced stretches (on the waveform's local peaks), and evenly every 5 ms
    through unvoiced ones."""
    marks = []
    t = 0
    step_unvoiced = max(1, int(rate * 0.005))
    while t < x.size:
        frame = min(f0.size - 1, t // hop)
        if f0[frame] > 0:
            period = int(rate / f0[frame])
            lo, hi = t, min(x.size, t + period)
            if marks and marks[-1] >= lo:
                lo = marks[-1] + max(1, period // 2)
            if lo >= x.size:
                break
            hi = max(hi, lo + 1)
            peak = lo + int(np.argmax(x[lo:hi]))
            marks.append(peak)
            t = peak + max(1, int(period * 0.75))
        else:
            marks.append(t)
            t += step_unvoiced
    return np.array(sorted(set(marks)), dtype=np.int64)


def repitch(x: np.ndarray, rate: int, ratio: float = 1.0, flatten: float = 0.0, quantize: float = 0.0) -> np.ndarray:
    """TD-PSOLA: the voice's pitch moved frame by frame (target_pitch), its timing and formants kept."""
    f0, hop = track_pitch(x, rate)
    if not np.any(f0 > 0):
        return x
    # A frame most of an octave away from the phrase's median is a tracking slip (or creak): it only takes the whole
    # voice's ratio, and is not flattened by a wrong amount.
    centre = float(np.median(f0[f0 > 0]))
    slip = (f0 > 0) & (np.abs(np.log2(np.maximum(f0, 1e-9) / centre)) > 0.85)
    target = target_pitch(np.where(slip, 0.0, f0), ratio, flatten, quantize)
    target[slip] = f0[slip] * ratio
    marks = _marks(x, rate, f0, hop)
    if marks.size < 3:
        return x
    out = np.zeros(x.size + rate // 10)
    weight = np.zeros_like(out)
    step_unvoiced = max(1, int(rate * 0.005))
    t = float(marks[0])
    while t < x.size:
        frame = min(f0.size - 1, int(t) // hop)
        voiced = f0[frame] > 0 and target[frame] > 0
        period_out = rate / target[frame] if voiced else step_unvoiced
        # The analysis mark nearest this output time, and its own period, set the grain.
        k = int(np.clip(np.searchsorted(marks, t), 1, marks.size - 1))
        k = k if abs(marks[k] - t) < abs(marks[k - 1] - t) else k - 1
        centre = int(marks[k])
        period_in = int(rate / f0[frame]) if voiced else step_unvoiced
        half = max(2, period_in)
        lo, hi = max(0, centre - half), min(x.size, centre + half)
        grain = x[lo:hi] * np.hanning(2 * half + 1)[lo - (centre - half):hi - (centre - half)]
        start = int(round(t)) - (centre - lo)
        a, b = max(0, start), min(out.size, start + grain.size)
        if b > a:
            out[a:b] += grain[a - start:b - start]
            weight[a:b] += np.hanning(2 * half + 1)[lo - (centre - half):hi - (centre - half)][a - start:b - start]
        t += max(1.0, period_out)
    # The windows' overlap varies with the new period: divide it out where it is not tiny.
    out = out[:x.size]
    weight = weight[:x.size]
    smooth = np.convolve(weight, np.ones(64) / 64, mode="same")
    return out / np.maximum(smooth, 0.5)


# ---- spectrum --------------------------------------------------------------------------------------------------


def _stft(x: np.ndarray, size: int, hop: int) -> np.ndarray:
    padded = np.pad(x, (size, size))
    return np.fft.rfft(_frames(padded, size, hop) * np.hanning(size)[None, :], axis=1)


def _istft(spec: np.ndarray, size: int, hop: int, length: int) -> np.ndarray:
    frames = np.fft.irfft(spec, n=size, axis=1) * np.hanning(size)[None, :]
    out = np.zeros(size + hop * (frames.shape[0] - 1))
    norm = np.zeros_like(out)
    window = np.hanning(size) ** 2
    for i, frame in enumerate(frames):
        out[i * hop:i * hop + size] += frame
        norm[i * hop:i * hop + size] += window
    out = out / np.maximum(norm, 1e-6)
    return out[size:size + length]


def warp_formants(x: np.ndarray, rate: int, factor: float) -> np.ndarray:
    """The spectral envelope (a liftered cepstrum) stretched along frequency by `factor`, the harmonics (pitch) kept."""
    size, hop = 1024, 256
    spec = _stft(x, size, hop)
    mag, phase = np.abs(spec), np.angle(spec)
    log = np.log(np.maximum(mag, 1e-9))
    cep = np.fft.irfft(log, n=size, axis=1)
    lifter = max(8, int(rate / 1000 * 1.1))  # about 1.1 ms of quefrency: the envelope, not the harmonics
    cep[:, lifter:size - lifter] = 0.0
    envelope = np.fft.rfft(cep, n=size, axis=1).real
    bins = np.arange(mag.shape[1], dtype=np.float64)
    warped = np.empty_like(envelope)
    for i in range(envelope.shape[0]):
        warped[i] = np.interp(bins / factor, bins, envelope[i], right=envelope[i, -1])
    new_mag = np.exp(log - envelope + warped)
    return _istft(new_mag * np.exp(1j * phase), size, hop, x.size)


def band_limit(x: np.ndarray, rate: int, low: float, high: float) -> np.ndarray:
    """A gentle band-pass, zero-phase (the whole clip at once): 12 dB/octave skirts."""
    n = x.size
    f = np.fft.rfftfreq(n, 1.0 / rate)
    spectrum = np.fft.rfft(x)
    gain = np.ones_like(f)
    if low > 0:
        gain *= 1.0 / np.sqrt(1.0 + (low / np.maximum(f, 1e-3)) ** 4)
    if high < rate / 2:
        gain *= 1.0 / np.sqrt(1.0 + (f / high) ** 4)
    return np.fft.irfft(spectrum * gain, n=n)


def add_sheen(x: np.ndarray, rate: int, db: float) -> np.ndarray:
    """A high shelf of `db` above about 5 kHz, and a faint soft-clipped copy of that band (a clean, glassy edge)."""
    n = x.size
    f = np.fft.rfftfreq(n, 1.0 / rate)
    spectrum = np.fft.rfft(x)
    shelf = 1.0 / (1.0 + np.exp(-(f - 5000.0) / 700.0))
    high = np.fft.irfft(spectrum * shelf, n=n)
    top = float(np.max(np.abs(high))) or 1.0
    excited = np.tanh(3.0 * high / top) * top / 3.0
    return x + high * (10 ** (db / 20) - 1.0) + 0.15 * excited * (db / 3.0)


def comb(x: np.ndarray, rate: int, ms: float, feedback: float, mix: float) -> np.ndarray:
    """A feedback comb y[n] = x[n] + g y[n - D], blended in: resonances every 1000/ms Hz."""
    delay = max(1, int(rate * ms / 1000))
    g = float(np.clip(feedback, 0.0, 0.9))
    y = x.copy()
    # Block recursion: each block of `delay` samples depends only on the block before it.
    for start in range(delay, y.size, delay):
        end = min(y.size, start + delay)
        y[start:end] += g * y[start - delay:end - delay]
    y *= (1.0 - g)
    return x * (1.0 - mix) + y * mix


def room(x: np.ndarray, rate: int, mix: float, ms: float) -> np.ndarray:
    """A short clean room: a handful of early reflections and an exponentially fading diffuse tail, by convolution."""
    length = max(1, int(rate * ms / 1000))
    rng = np.random.default_rng(7)  # the same room every time
    t = np.arange(length) / rate
    tail = rng.standard_normal(length) * np.exp(-t / (ms / 1000 / 6.9))  # -60 dB at `ms`
    tail = band_limit(tail, rate, 300.0, 7000.0)
    impulse = 0.35 * tail / (np.sqrt(np.sum(tail ** 2)) or 1.0)
    for delay_ms, gain in ((7.0, 0.32), (11.3, 0.24), (17.9, 0.18), (23.1, 0.12), (31.7, 0.08)):
        k = int(rate * delay_ms / 1000)
        if k < length:
            impulse[k] += gain
    n = 1 << int(np.ceil(np.log2(x.size + length)))
    wet = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(impulse, n), n)[:x.size]
    return x * (1.0 - mix) + wet * mix
