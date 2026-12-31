#!/usr/bin/env python3
"""Master the 14 offline scenes. Requires NumPy, ffmpeg and the original WAVs.

Usage: python3 tools/mix_ambient_audio.py FIELD_DIR SOUND_DIR OUTPUT_DIR [scene ...]
FIELD_DIR contains the previous M4As and their Audio-Generation-Manifest.json.
SOUND_DIR contains the named Sound WAVs. Use the 62 s thunder.wav identified
in Product/Audio-Generation-Manifest.json. Nothing is generated at app runtime.
"""
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

RATE = 48_000
# Field EQ, Sound EQ, relative RMS in dB, clean Sound regions in seconds.
# The original recordings set each scene's full duration and remain continuous.
RECIPES = {
    'rain': ('treble=g=-2:f=4700', 'highpass=f=325,lowpass=f=7800', -5, [(1, 63)]),
    # Source in/out, placement in the field recording (seconds), trim (dB).
    'thunder': ('highpass=f=50', 'highpass=f=38,bass=f=185:g=6,lowpass=f=3200', 5,
                [(30.5, 44, 0.68, 2), (16.4, 28, 27.6, -0.5), (45.5, 59, 51, 0), (1.5, 15, 82.5, -1)]),
    'ocean': ('highpass=f=65,treble=g=-2:f=4600', 'highpass=f=235,lowpass=f=6900', -5, [(0, 29), (38, 42), (46, 65)]),
    'wind': ('highpass=f=110,treble=g=-2.5:f=3600', 'highpass=f=180,lowpass=f=5800', -2, [(1, 5), (13, 49), (56, 63)]),
    'forest_stream': ('lowpass=f=8000', 'highpass=f=160,lowpass=f=4800', -2, [(1, 6), (18, 23), (27, 33), (38, 48), (54, 59)]),
    'summer_night': ('equalizer=f=3660:t=q:w=1.6:g=-3,treble=g=-10:f=4800', 'highpass=f=145,lowpass=f=2300', 2, [(2, 79)]),
    'forest_morning': ('equalizer=f=3200:t=q:w=0.9:g=-4,treble=g=-2:f=4900', 'highpass=f=140,lowpass=f=5400', -1, [(2, 8), (16, 23), (27, 46), (55, 64), (67, 71)]),
    'campfire': ('highpass=f=78,lowpass=f=5900', 'highpass=f=100,lowpass=f=4400', -5, [(5, 30), (36, 42), (45, 64)]),
    'fan': ('highpass=f=34', 'highpass=f=60,lowpass=f=5100', -3, [(4, 65)]),
    'train': ('highpass=f=33', 'highpass=f=75,lowpass=f=3200', -1, [(1, 11), (15, 20), (24, 85)]),
    'cabin': ('lowpass=f=4400', 'highpass=f=37,lowpass=f=4100', 0, [(2, 71)]),
    'air_conditioner': ('highpass=f=65,lowpass=f=1700', 'highpass=f=105,lowpass=f=3600', 3, [(4, 69)]),
    'quiet_cafe': ('highpass=f=95,lowpass=f=1600', 'highpass=f=270,lowpass=f=1600', -14, [(5, 12), (17.6, 22.5), (24.8, 28), (39.3, 46), (73, 77.5), (80, 84)]),
    'warm_laundry': ('highpass=f=40,lowpass=f=3300', 'highpass=f=62,lowpass=f=2600', -2, [(8, 61), (66, 75)]),
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def decode(path, eq):
    raw = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', path, '-af', eq,
                                   '-ar', str(RATE), '-ac', '2', '-f', 'f32le', '-'])
    return np.frombuffer(raw, '<f4').reshape(-1, 2).copy()


def rms(samples):
    return np.sqrt(np.mean(samples * samples))


def db(value):
    return 20 * np.log10(np.maximum(value, 1e-8))


def gain(decibels):
    return 10 ** (decibels / 20)


def overlap(a, b, seconds):
    length = min(int(RATE * seconds), len(a) // 3, len(b) // 3)
    angle = np.linspace(0, np.pi / 2, length, dtype='f')[:, None]
    join = a[-length:] * np.cos(angle) + b[:length] * np.sin(angle)
    return np.concatenate((a[:-length], join, b[length:]))


def extend(bed, frames):
    # Vary the offset and perspective at each edit so that a close detail
    # never repeats in lockstep with the underlying field recording.
    result = bed
    offsets = (0.17, 0.05, 0.23, 0.11, 0.08, 0.27, 0.14, 0.02)
    if len(bed) < RATE:
        raise ValueError("No usable audio for the detail layer")
    index = 0
    while len(result) < frames:
        offset = offsets[index % len(offsets)]
        part = bed[int(len(bed) * offset):]
        result = overlap(result, part[:, ::-1] if index % 2 == 0 else part, 3.1 + 0.4 * index)
        index += 1
    return result[:frames]


def smooth_gain(samples, block, levels):
    centers = (np.arange(len(levels)) + 0.5) * block
    samples *= np.interp(np.arange(len(samples)), centers, gain(levels))[:, None]


def soften_peaks(samples, crest):
    # Stereo-linked 5 ms lookahead. Lower only outlying ticks, before the
    # scene mix, leaving the other layer present during each transient.
    block = RATE // 200
    frames = samples[:len(samples) // block * block].reshape(-1, block * 2)
    peaks = db(np.max(np.abs(frames), axis=1))
    envelope = np.max(np.lib.stride_tricks.sliding_window_view(
        np.pad(peaks, (3, 1), mode='edge'), 5), axis=1)
    reduction = np.minimum(0, db(np.median(np.sqrt(np.mean(frames ** 2, axis=1)))) + crest - envelope)
    smooth_gain(samples, block, reduction)


def level(samples, amount):
    # Slow linked gain for moving waves, birds and storm swells. Preserve
    # quiet gaps, cap any boost and avoid chasing each individual call.
    block = RATE // 4
    energy = np.mean(samples[:len(samples) // block * block].reshape(-1, block * 2) ** 2, axis=1)
    envelope = db(np.sqrt(np.convolve(np.pad(energy, 4, mode='edge'), np.ones(9) / 9, 'valid')))
    smooth_gain(samples, block, np.clip((np.median(envelope) - envelope) * amount, -9, 4))


def measure(path):
    output = subprocess.run(['ffmpeg', '-nostats', '-hide_banner', '-i', path,
                             '-af', 'ebur128=peak=true:framelog=verbose', '-f', 'null', '-'],
                            stderr=subprocess.PIPE, check=True, text=True).stderr
    return [float(re.search(r'\b' + key + r':\s+([-\d.]+)', output).group(1))
            for key in ('I', 'Peak', 'LRA')]


def mix_thunder(field, base, raw, cues, relative_db):
    if len(raw) != 62 * RATE:
        raise ValueError("Thunder cues require the 62-second rolling thunder recording")
    # Lift the rain between rolls without bringing up the microphone wind.
    rain = decode(field, 'highpass=f=650,highpass=f=650,lowpass=f=6400')[17 * RATE:81 * RATE]
    soften_peaks(rain, 14)
    level(rain, 0.7)
    rain = extend(rain, len(base))
    rain *= gain(np.interp(np.arange(len(base)) / RATE, [62, 78, 85], [0, 4, 0]))[:, None]
    level(base, 0.52)
    base /= rms(base)
    base += rain / rms(rain) * gain(-8.5)

    # Place each clap separately so the loop never repeats a partial roll.
    for a, b, offset, trim in cues:
        clap = raw[int(a * RATE):int(b * RATE)]
        soften_peaks(clap, 28)
        level(clap, 0.26)
        clap[:RATE // 4] *= np.linspace(0, 1, RATE // 4)[:, None]
        clap[-RATE:] *= np.linspace(1, 0, RATE)[:, None]
        start = round(offset * RATE)
        base[start:start + len(clap)] += clap * (gain(relative_db + trim) / rms(clap))
    level(base, 0.28)


def master(name, field, sound, target):
    field_eq, sound_eq, relative_db, regions = RECIPES[name]
    base = decode(field, field_eq)
    raw = decode(sound, sound_eq)
    if name in ('ocean', 'summer_night'):
        # Keep the quieter detail layer audible when folded to mono.
        raw[:] = 0.62 * raw + 0.38 * raw.mean(axis=1, keepdims=True)
    if name == 'thunder':
        mix_thunder(field, base, raw, regions, relative_db)
    else:
        parts = [raw[int(a * RATE):int(b * RATE)] for a, b in regions]
        mix_bed(name, base, parts, relative_db)
    # Match L/R energy with a single fixed trim for the entire file.
    base *= rms(base) / np.sqrt(np.mean(base ** 2, axis=0, dtype=np.float64))
    base *= 0.08 / rms(base)
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        encode(base, name, Path(work) / 'mix.wav', target)
    integrated, peak, lra = measure(target)
    print(name, integrated, 'LUFS', peak, 'dBTP', lra, 'LU', flush=True)


def duck(samples, center, radius, reduction):
    # Pull a distracting detail back into the continuous second layer.
    start = round((center - radius) * RATE)
    length = round(2 * radius * RATE)
    samples[start:start + length] *= gain(-reduction * np.hanning(length))[:, None]


def patch(samples, center, radius, source):
    # Blend a clean section of the same recording across a close mic bump.
    start = round((center - radius) * RATE)
    length = round(2 * radius * RATE)
    offset = round(source * RATE)
    region = samples[start:start + length]
    angle = np.minimum(1, np.hanning(length) * 2)[:, None] * (np.pi / 2)
    region[:] = region * np.cos(angle) + samples[offset:offset + length] * np.sin(angle)


def soften_swells(samples, headroom):
    # Lower only close calls and loud crests. Track both channels together.
    block = RATE // 8
    frames = samples[:len(samples) // block * block].reshape(-1, block * 2)
    levels = db(np.sqrt(np.mean(frames ** 2, axis=1)))
    peaks = np.max(np.lib.stride_tricks.sliding_window_view(
        np.pad(levels, (2, 1), mode='edge'), 4), axis=1)
    smooth_gain(samples, block, np.minimum(0, np.median(levels) + headroom - peaks) * 0.65)


def mix_bed(name, base, parts, relative_db):
    bed = parts[0]
    for part in parts[1:]:
        bed = overlap(bed, part, 1.4)
    if name == 'wind':
        # The two microphone gusts at 51 and 54 s mask the rustling leaves.
        patch(base, 53.5, 4.2, 39.8)
    if name == 'ocean':
        patch(base, 49.3, 1.7, 21)
        for center, radius in ((37.75, 0.65), (42.28, 0.46), (55.58, 1.25)):
            duck(base, center, radius, 12)
        soften_swells(base, 8)
    if name == 'air_conditioner':
        # Repair the short ticks before the vent recording is extended.
        for center in (3.06, 19.99, 29.43, 42.96):
            patch(bed, center, 0.16, center - 0.8)
    if name == 'warm_laundry':
        # Remove two metallic ticks before they repeat over the drum.
        for center in (8.71, 22.21):
            patch(bed, center, 0.16, center - 0.8)
    if name == 'cabin':
        # Short seat squeaks stand out against the sustained engines.
        for center in (3.37, 69.50, 131.88):
            patch(base, center, 0.22, center - 1)
    if name == 'forest_morning':
        soften_swells(base, 4)
    if name == 'campfire':
        # Replace close bursts with matching embers from the same field bed.
        for offset in (2.2, 35.3, 56.4, 86.7, 105.1, 129.9, 156.7, 173.5):
            center = round((offset + 0.05) * RATE)
            radius = RATE // 2
            region = base[center - radius:center + radius]
            weight = np.minimum(1, 2 * np.hanning(len(region)))[:, None]
            region += (base[10 * RATE:11 * RATE] - region) * weight
    if name == 'train':
        # Replace the brief release of air in the carriage with nearby rails.
        start, end = 11 * RATE, 15 * RATE
        clean = base[30 * RATE:34 * RATE]
        fade = np.minimum(1, np.minimum(np.arange(end - start), np.arange(end - start)[::-1]) / (RATE * 0.6))
        base[start:end] = base[start:end] * (1 - fade[:, None]) + clean * fade[:, None]
    if name == 'quiet_cafe':
        # Overlapping tables push individual words into the background.
        for center in (74.6, 78.75, 82.9, 91.55):
            duck(base, center, 1.3, 8)
        soften_swells(base, 2)
        room = overlap(base, base, 3.0)
        for delay in (33, 79):
            base += room[delay * RATE:delay * RATE + len(base), ::-1] * 0.88
    if name == 'campfire':
        soften_peaks(base, 13)
        soften_peaks(bed, 13)
    else:
        soften_peaks(bed, 15 if name in ('rain', 'quiet_cafe', 'warm_laundry') else 20)
    level(bed, 0.48)
    bed = extend(bed, len(base))
    base += bed * (gain(relative_db) * rms(base) / rms(bed))
    level(base, 0.38 if name == 'ocean' else 0.55)


def encode(base, name, temp, target):
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(RATE),
                    '-ac', '2', '-i', '-', '-c:a', 'pcm_f32le', temp], input=base.tobytes(), check=True)
    loudness, _, _ = measure(temp)
    goal = -20.7 if name == 'thunder' else -20.4
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', temp, '-af',
                    f'volume={goal - loudness:.2f}dB,alimiter=limit=0.59:attack=5:release=90:level=0:latency=1',
                    '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', target], check=True)


if __name__ == '__main__':
    field_dir, sound_dir, output = map(Path, sys.argv[1:4])
    if output.resolve() in (field_dir.resolve(), sound_dir.resolve()):
        sys.exit("Use a separate output directory")
    output.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((field_dir / 'Audio-Generation-Manifest.json').read_text())
    for scene in sys.argv[4:] or RECIPES:
        entry = next(a for a in manifest['recordedAssets'] if a['id'] == scene)
        field = field_dir / (scene + '.m4a')
        target = output / field.name
        if sha(field) != entry['processedSHA256'] or target.is_symlink():
            raise ValueError(f'Invalid field source or output path for {scene}')
        master(scene, field, sound_dir / (scene + '.wav'), target)
