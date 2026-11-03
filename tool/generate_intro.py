"""Reproduce Flick's original Light Cut cue using only Python's standard library."""
import math
import struct
import wave
from pathlib import Path

RATE = 44100
DURATION = 1.65


def envelope(t, start, end):
    if not start < t < end:
        return 0.0
    return math.sin(math.pi * (t - start) / (end - start)) ** 2


samples = []
for i in range(round(RATE * DURATION)):
    t = i / RATE
    sweep = max(0.0, t - 0.25)
    shimmer = envelope(t, 0.25, 1.12) * (
        math.sin(2 * math.pi * (540 * sweep + 190 * sweep * sweep))
        + 0.35 * math.sin(2 * math.pi * (810 * sweep + 285 * sweep * sweep))
    )
    accent = envelope(t, 0.68, 1.60) * sum(
        amplitude * math.sin(2 * math.pi * frequency * t)
        for frequency, amplitude in [(196, 1.0), (294, 0.35), (392, 0.18)]
    )
    samples.append(0.11 * shimmer + 0.21 * accent)

assert len(samples) == round(RATE * DURATION)
assert max(map(abs, samples)) < 0.5
assert samples[0] == samples[-1] == 0
target = Path(__file__).resolve().parents[1] / "android/app/src/main/res/raw/flick_intro.wav"
target.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(target), "wb") as output:
    output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
    output.writeframes(b"".join(struct.pack("<h", round(value * 32767)) for value in samples))
print(f"Generated {target.name}: {len(samples) / RATE:.2f}s, mono PCM, no clipping")
