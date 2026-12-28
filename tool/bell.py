"""Makes the sound the phone rings with for new work: a capsule that closes.

Run from the repository root after changing the notes below. It needs nothing but Python:

    python3 tool/bell.py

Two clicks a moment apart, each ringing on as a note. The second one is higher and stays
longer, so it sounds finished and not like a question.

Android keeps the sound a channel was made with. After a change, give the channel `work` in
lib/core/services/alerts.dart a new name as well, or phones go on with the old sound.
"""

import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
LENGTH = 1.1

# When a half of the capsule clicks in, the note it rings with, and how long that stays.
FIRST = (0.0, 880.00, 0.13, 0.75)
SECOND = (0.17, 1174.66, 0.26, 1.0)

# What makes the note sound like glass: how many times higher, how loud, how much shorter.
OVERTONES = [(1.0, 1.0, 1.0), (2.0, 0.42, 0.62), (3.01, 0.2, 0.4), (5.03, 0.07, 0.22)]

# Phones look for the sound under this name.
TARGETS = [
    Path("android/app/src/main/res/raw/new_work.wav"),
    Path("ios/Runner/new_work.wav"),
]


def click(t, noise):
    """Two hard halves that meet: a tick, and a little of the hand that holds them."""
    if t < 0 or t > 0.05:
        return 0.0
    tick = noise * math.exp(-t / 0.0022) * 0.55
    body = math.sin(2 * math.pi * 210 * t) * math.exp(-t / 0.012) * 0.45
    return tick + body


def note(t, pitch, stay, loud):
    if t < 0:
        return 0.0
    # A few thousandths of a second to get loud, or it would crack.
    rise = 1 - math.exp(-t / 0.0025)
    return loud * rise * sum(
        strength * math.sin(2 * math.pi * pitch * times * t) * math.exp(-t / (stay * short))
        for times, strength, short in OVERTONES
    )


def sound():
    dice = random.Random(7)
    samples = []
    for i in range(int(RATE * LENGTH)):
        t = i / RATE
        noise = dice.uniform(-1, 1)
        value = 0.0
        for at, pitch, stay, loud in (FIRST, SECOND):
            value += note(t - at, pitch, stay, loud) + click(t - at, noise) * loud
        # Quiet at the very end, whatever still rings.
        samples.append(value * min(1.0, (LENGTH - t) / 0.12))
    loudest = max(abs(s) for s in samples)
    # A phone's speaker is small. Rounding off the tips makes the sound fuller at the same height.
    full = math.tanh(1.6)
    return [math.tanh(1.6 * s / loudest) / full * 0.92 for s in samples]


def main():
    data = b"".join(struct.pack("<h", round(s * 32767)) for s in sound())
    for path in TARGETS:
        path.parent.mkdir(parents=True, exist_ok=True)
        with wave.open(str(path), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(data)
        print(path, f"{path.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
