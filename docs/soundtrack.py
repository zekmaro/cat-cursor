"""Makes the video's music and sound effects from scratch, so there is nothing to license.

soundtrack.py <events.txt> <out.wav>   (events are what `DeskCat --demo` prints)
"""
import sys, wave
import numpy as np

RATE, BEAT = 44100, 60 / 118
events = [(float(t), what) for t, _, what in (l.strip().partition(" ") for l in open(sys.argv[1])) if what]
length = max(t for t, _ in events) + 0.05
mix = np.zeros(int((length + 3) * RATE))
rng = np.random.default_rng(3)


def add(at, sound, gain):
    i = int(at * RATE)
    n = min(len(sound), len(mix) - i)
    if n > 0:
        mix[i:i + n] += sound[:n] * gain


def ticks(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def hz(note):
    return 440 * 2 ** ((note - 69) / 12)


def mallet(note, seconds=0.6):
    t, f = ticks(seconds), hz(note)
    return (np.sin(2 * np.pi * f * t) * np.exp(-6 * t) + 0.35 * np.sin(2 * np.pi * 4 * f * t) * np.exp(-22 * t)) * np.minimum(1, t / 0.003)


def bass(note):
    t = ticks(BEAT * 0.9)
    return np.tanh(1.6 * np.sin(2 * np.pi * hz(note) * t)) * np.exp(-3.5 * t) * np.minimum(1, t / 0.006)


def glide(f0, f1, seconds, shape=1.0):
    t = ticks(seconds)
    f = f0 + (f1 - f0) * (t / seconds) ** shape
    return np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.sin(np.pi * t / seconds) ** 0.6


t = ticks(0.16); kick = np.sin(2 * np.pi * (48 * t + 5 * (1 - np.exp(-t * 34)))) * np.exp(-20 * t)
t = ticks(0.05); hat = np.diff(rng.standard_normal(len(t) + 1)) * np.exp(-90 * t)
t = ticks(0.10); snap = np.diff(rng.standard_normal(len(t) + 1)) * np.exp(-38 * t)

# Four bars, round and round: C  Am  F  G
chords = [(48, (60, 64, 67)), (45, (60, 64, 69)), (41, (60, 65, 69)), (43, (59, 62, 67))]
tunes = [[76, 0, 79, 76, 0, 72, 74, 0], [76, 0, 72, 69, 0, 72, 76, 0], [77, 0, 76, 72, 0, 69, 72, 0], [74, 0, 71, 74, 79, 0, 74, 0],
         [79, 0, 76, 79, 0, 84, 79, 0], [81, 79, 76, 0, 72, 0, 76, 0], [77, 0, 81, 77, 0, 72, 77, 0], [79, 0, 74, 71, 74, 0, 79, 0]]
bar = 0
while bar * 4 * BEAT < length:
    at = bar * 4 * BEAT
    root, chord = chords[bar % 4]
    for b in range(4):
        add(at + b * BEAT, kick, 0.55 if b % 2 == 0 else 0.0)
        add(at + b * BEAT, snap, 0.10 if b % 2 else 0.0)
        add(at + (b + 0.5) * BEAT, hat, 0.05)
        add(at + b * BEAT, bass(root + (7 if b == 3 else 0)), 0.22)
        for n in chord:
            add(at + (b + 0.5) * BEAT, mallet(n, 0.3), 0.06)
    for i, n in enumerate(tunes[bar % 8]):
        if n:
            add(at + i * BEAT / 2, mallet(n), 0.17)
    bar += 1

for at, what in events:
    if what == "click":
        add(at, glide(900, 500, 0.05), 0.30)
    elif what == "jump":
        add(at, glide(260, 760, 0.20, 0.7), 0.22)
    elif what == "fall":
        add(at, glide(1250, 280, 0.45), 0.24)
    elif what == "land":
        add(at, glide(170, 70, 0.13), 0.55)
    elif what == "chirp":
        for k in range(3):
            add(at + k * 0.11, glide(2500, 3500, 0.07), 0.12)
    elif what == "snore":
        for k in range(2):
            add(at + 0.4 + k * 1.3, glide(130, 95, 0.75) * (1 + 0.5 * np.sin(2 * np.pi * 26 * ticks(0.75))), 0.12)

mix = mix[:int(length * RATE)]
fade = int(1.2 * RATE)
mix[-fade:] *= np.linspace(1, 0, fade)
mix = np.tanh(mix / np.abs(mix).max() * 1.1) * 0.85
with wave.open(sys.argv[2], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
    w.writeframes((mix * 32767).astype("<i2").tobytes())
