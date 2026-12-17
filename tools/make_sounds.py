"""Makes every sound effect of the game (#39). Python standard library only.

    python tools/make_sounds.py            write assets/sounds/*.wav
    python tools/make_sounds.py --check    make them again in memory, write nothing,
                                           and compare with the committed files; also
                                           checks length, peak and total size

Every sound is synthesised from sines, noise and envelopes with a fixed seed, so
running this again gives byte-identical files on the same Python. Nothing is
downloaded, so nothing needs a licence. To change a sound edit its function below
and run the script; to add one add a function and a row in SOUNDS, then add the
same name to the SOUNDS table in scripts/sound_fx.gd (docs/SOUND.md has the steps).

Every file is mono, 16-bit, 22050 Hz, fades in and out over a few milliseconds
(no click) and is scaled to peak at PEAK_DB. How loud each sound is in the game is
set in scripts/sound_fx.gd, not here.
"""
import io
import math
import os
import random
import struct
import sys
import wave

SEED = 3901
RATE = 22050
PEAK_DB = -4.0          # every file peaks here; the game's volume table sets the rest
FADE = 0.004            # seconds of fade in and out
MAX_SECONDS = 1.6
MAX_FILE_BYTES = 100 * 1024   # the issue allows 400 KB for all of them together
MAX_TOTAL_BYTES = 400 * 1024

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "sounds")


def samples(seconds):
    return range(int(seconds * RATE))


def sweep(start, end, seconds, curve=1.0):
    """Phase list of a tone gliding from `start` to `end` Hz (curve > 1 glides late)."""
    phase, out = 0.0, []
    count = int(seconds * RATE)
    for i in range(count):
        t = i / max(count - 1, 1)
        freq = start + (end - start) * (t ** curve)
        phase += 2.0 * math.pi * freq / RATE
        out.append(phase)
    return out


def decay(i, seconds):
    """Exponential decay with the given time constant."""
    return math.exp(-i / RATE / seconds)


def lowpassed_noise(rng, seconds, start_cut, end_cut):
    """White noise through a one-pole low-pass whose cut-off glides (0..1 of the rate)."""
    count = int(seconds * RATE)
    value, out = 0.0, []
    for i in range(count):
        cut = start_cut + (end_cut - start_cut) * i / max(count - 1, 1)
        value += cut * (rng.uniform(-1.0, 1.0) - value)
        out.append(value)
    return out


def mix(*tracks):
    length = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(length)]


def tone(freq, seconds, tau, harmonics=((1, 1.0),), start=0.0, total=None):
    """A decaying tone placed `start` seconds into a track of `total` seconds.
    It rises over 3 ms and falls to zero over the last 12 ms, so it never clicks."""
    total = total if total is not None else start + seconds
    out = [0.0] * int(total * RATE)
    first = int(start * RATE)
    count = int(seconds * RATE)
    attack, release = int(0.003 * RATE), int(0.012 * RATE)
    for i in range(count):
        t = i / RATE
        value = sum(a * math.sin(2.0 * math.pi * freq * h * t) for h, a in harmonics)
        edge = min(1.0, i / attack, (count - 1 - i) / release)
        if first + i < len(out):
            out[first + i] += value * decay(i, tau) * edge
    return out


# --- The sounds --------------------------------------------------------------


def shot(rng):
    seconds = 0.07
    phase = sweep(1500, 520, seconds)
    return [(math.sin(p) + 0.3 * math.sin(3 * p)) * decay(i, 0.03) for i, p in enumerate(phase)]


def explosion(rng):
    seconds = 0.6
    noise = lowpassed_noise(rng, seconds, 0.7, 0.04)
    thud = sweep(95, 32, seconds, 0.5)
    return [noise[i] * decay(i, 0.16) * 1.6 + math.sin(thud[i]) * decay(i, 0.22) for i in samples(seconds)]


def diver_lock(rng):
    # Two flat-topped beeps, a clean alarm and not a ping.
    return mix(*[tone(1500, 0.1, 1.0, ((1, 1.0), (3, 0.25), (5, 0.1)), start=start, total=0.3)
                 for start in (0.0, 0.16)])


def roll(rng):
    # Air rushing past: noise that swells, opens up and fades, over a low glide.
    seconds = 0.45
    noise = lowpassed_noise(rng, seconds, 0.06, 0.45)
    glide = sweep(150, 330, seconds, 0.7)
    count = len(noise)
    return [(noise[i] * 1.6 + 0.25 * math.sin(glide[i])) * math.sin(math.pi * i / (count - 1)) ** 2
            for i in range(count)]


def player_hit(rng):
    seconds = 0.5
    phase = sweep(240, 60, seconds, 0.6)
    noise = lowpassed_noise(rng, seconds, 0.5, 0.06)
    return [(math.sin(p) + 0.5 * math.copysign(1.0, math.sin(p))) * decay(i, 0.14) * 0.6
            + noise[i] * decay(i, 0.1) * 1.4 for i, p in enumerate(phase)]


def crystal(rng):
    total = 0.34
    return mix(*[tone(f, 0.2, 0.09, ((1, 1.0), (2, 0.3)), start=0.07 * n, total=total)
                 for n, f in enumerate((880, 1175, 1568))])


def boss_warning(rng):
    seconds = 1.1
    out, phase = [], 0.0
    for i in samples(seconds):
        t = i / RATE
        freq = 330 + 110 * math.sin(2.0 * math.pi * 3.0 * t)
        phase += 2.0 * math.pi * freq / RATE
        pulse = 0.65 + 0.35 * math.sin(2.0 * math.pi * 6.0 * t)
        out.append((math.sin(phase) + 0.4 * math.sin(2 * phase) + 0.2 * math.sin(3 * phase)) * pulse)
    return out


def boss_hit(rng):
    seconds = 0.25
    noise = lowpassed_noise(rng, seconds, 0.5, 0.1)
    ring = mix(tone(440, seconds, 0.07), tone(660, seconds, 0.06, ((1, 0.7),)), tone(910, seconds, 0.04, ((1, 0.4),)))
    return [ring[i] + noise[i] * decay(i, 0.03) * 1.2 for i in samples(seconds)]


def boss_shield(rng):
    seconds = 0.14
    phase = sweep(170, 100, seconds)
    noise = lowpassed_noise(rng, seconds, 0.12, 0.05)
    return [math.sin(p) * decay(i, 0.05) + noise[i] * decay(i, 0.03) * 0.6 for i, p in enumerate(phase)]


def _notes(freqs, step, last, tau, harmonics):
    total = step * (len(freqs) - 1) + last
    return mix(*[tone(f, last if n == len(freqs) - 1 else step * 1.6, tau, harmonics, start=step * n, total=total)
                 for n, f in enumerate(freqs)])


def level_clear(rng):
    # A shorter, lower cousin of the victory tune: the run goes on.
    return _notes((392.0, 523.25, 659.25), 0.13, 0.45, 0.22, ((1, 1.0), (2, 0.35), (3, 0.12)))


def upgrade(rng):
    # Two quick notes going up, like a part clicking into place.
    return _notes((659.25, 987.77), 0.07, 0.2, 0.07, ((1, 1.0), (2, 0.5), (4, 0.15)))


def victory(rng):
    return _notes((523.25, 659.25, 783.99, 1046.5), 0.16, 0.7, 0.35, ((1, 1.0), (2, 0.35), (3, 0.12)))


def game_over(rng):
    return _notes((440.0, 349.23, 293.66, 220.0), 0.24, 0.6, 0.3, ((1, 1.0), (2, 0.2), (3, 0.3)))


SOUNDS = {
    "shot": shot,
    "explosion": explosion,
    "diver_lock": diver_lock,
    "roll": roll,
    "player_hit": player_hit,
    "crystal": crystal,
    "boss_warning": boss_warning,
    "boss_hit": boss_hit,
    "boss_shield": boss_shield,
    "level_clear": level_clear,
    "upgrade": upgrade,
    "victory": victory,
    "game_over": game_over,
}


# --- Writing -------------------------------------------------------------------


def render(name):
    """The 16-bit samples of one sound: faded at both ends and scaled to PEAK_DB."""
    raw = SOUNDS[name](random.Random("%d-%s" % (SEED, name)))
    fade = int(FADE * RATE)
    for i in range(min(fade, len(raw))):
        gain = i / fade
        raw[i] *= gain
        raw[-1 - i] *= gain
    peak = max(abs(v) for v in raw)
    scale = (10.0 ** (PEAK_DB / 20.0)) * 32767.0 / peak
    return [int(round(v * scale)) for v in raw]


def wav_bytes(pcm):
    data = io.BytesIO()
    with wave.open(data, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(struct.pack("<%dh" % len(pcm), *pcm))
    return data.getvalue()


def report(name, pcm, size):
    peak = max(abs(v) for v in pcm) / 32767.0
    return "%-13s %5.2f s  peak %5.1f dBFS  %6d bytes" % (name, len(pcm) / RATE, 20.0 * math.log10(peak), size)


def main():
    check = "--check" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    total, problems = 0, []
    for name in SOUNDS:
        pcm = render(name)
        data = wav_bytes(pcm)
        total += len(data)
        print(report(name, pcm, len(data)))
        peak_db = 20.0 * math.log10(max(abs(v) for v in pcm) / 32767.0)
        if peak_db > -3.0:
            problems.append("%s peaks at %.2f dBFS (limit -3)" % (name, peak_db))
        if len(pcm) / RATE > MAX_SECONDS:
            problems.append("%s is longer than %.1f s" % (name, MAX_SECONDS))
        if len(data) > MAX_FILE_BYTES:
            problems.append("%s is %d bytes (limit %d)" % (name, len(data), MAX_FILE_BYTES))
        if pcm[0] != 0 or pcm[-1] != 0:
            problems.append("%s does not start and end at zero (click)" % name)
        path = os.path.join(OUT, name + ".wav")
        if check:
            with open(path, "rb") as handle:
                if handle.read() != data:
                    problems.append("%s differs from the committed file" % name)
        else:
            with open(path, "wb") as handle:
                handle.write(data)
    print("total %d bytes (limit %d)" % (total, MAX_TOTAL_BYTES))
    if total > MAX_TOTAL_BYTES:
        problems.append("all sounds together are %d bytes" % total)
    for problem in problems:
        print("PROBLEM:", problem)
    sys.exit(1 if problems else 0)


main()
