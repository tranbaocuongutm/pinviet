#!/usr/bin/env python3
"""Tạo tiếng phím cho iPhone và Android: assets/tieng/{em,co}.wav. Tự tổng hợp, không lấy từ đâu."""
import math, random, struct, wave
from pathlib import Path

RATE = 44100
random.seed(7)


def write(name, ms, sample):
    n = RATE * ms // 1000
    data = [sample(i / RATE) * min(1, (n - i) / 200) for i in range(n)]
    top = max(map(abs, data))
    with wave.open(str(Path(__file__).parent.parent / "assets/tieng" / f"{name}.wav"), "wb") as w:
        w.setparams((1, 2, RATE, 0, "NONE", ""))
        w.writeframes(b"".join(struct.pack("<h", int(x / top * 21000)) for x in data))


def noise():
    return random.uniform(-1, 1)


# Êm: tiếng gỗ trầm. Cơ: hai nhịp tách, như phím lún xuống rồi chạm đáy.
write("em", 60, lambda t: math.sin(2 * math.pi * 330 * t) * math.exp(-t * 95) + 0.12 * noise() * math.exp(-t * 420))
write("co", 75, lambda t: (0.9 * noise() + math.sin(2 * math.pi * 2100 * t)) * math.exp(-t * 480)
      + (0.7 * noise() + math.sin(2 * math.pi * 620 * t)) * math.exp(-(t - 0.018) * 210) * (t > 0.018))
