"""Synthesises Bula's alert tones (original, no third-party audio) into
apps/prototype/assets/sounds/. Deterministic: same bytes on every run.
Run from apps/prototype: python ../../tools/prototype/gen_alert_sounds.py

  kitchen.wav  new order for the kitchen: "ding-dong", twice
  waiter.wav   food ready / kitchen problem for the waiter: rising triple chime
  cashier.wav  bill requested for the cashier: two-note bell
Mono 16-bit PCM, 22 050 Hz, bell-like (fundamental + soft overtones with an
exponential decay), peak at about -3 dBFS."""
import math
import struct
import wave

RATE = 22050


def bell(freq, dur, decay=4.5):
    n = int(RATE * dur)
    out = []
    for i in range(n):
        t = i / RATE
        env = math.exp(-decay * t) * min(1.0, t / 0.004)  # 4 ms attack
        s = (math.sin(2 * math.pi * freq * t)
             + 0.35 * math.sin(2 * math.pi * freq * 2.0 * t)
             + 0.12 * math.sin(2 * math.pi * freq * 3.01 * t))
        out.append(env * s)
    return out


def silence(dur):
    return [0.0] * int(RATE * dur)


def mix(*parts):
    """Concatenate parts given as (start_seconds, samples), overlapping."""
    end = max(int(s * RATE) + len(x) for s, x in parts)
    buf = [0.0] * end
    for s, x in parts:
        o = int(s * RATE)
        for i, v in enumerate(x):
            buf[o + i] += v
    return buf


def write(name, samples):
    peak = max(abs(v) for v in samples) or 1.0
    gain = 0.70 / peak  # about -3 dBFS
    with wave.open(f'assets/sounds/{name}', 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(
            struct.pack('<h', int(max(-1, min(1, v * gain)) * 32767))
            for v in samples))
    print(name, f'{len(samples) / RATE:.2f} s')


# Kitchen: E5 then C5 ("ding-dong"), twice: easy to hear over a busy stove.
write('kitchen.wav', mix(
    (0.00, bell(659.25, 0.9)), (0.32, bell(523.25, 1.1)),
    (1.05, bell(659.25, 0.9)), (1.37, bell(523.25, 1.1))))
# Waiter: C6, E6, G6 rising: "your food is ready".
write('waiter.wav', mix(
    (0.00, bell(1046.5, 0.7, 6)), (0.14, bell(1318.5, 0.7, 6)),
    (0.28, bell(1568.0, 1.0, 5))))
# Cashier: A5 then D6, a counter bell.
write('cashier.wav', mix(
    (0.00, bell(880.0, 0.8, 5)), (0.22, bell(1174.7, 1.2, 4))))
