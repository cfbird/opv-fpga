#!/usr/bin/env python3
"""Test signal as the bladeRF x40 delivers it: 12-bit IQ at 3468.8 kS/s, signal at +867.2 kHz, DC offset.   gen8.py FRAMES ESN0_DB OFFSET_HZ PPM SEED LEVEL OUT  -> OUT.i16, OUT.ref"""
import os, subprocess, sys
import numpy as np
from scipy.signal import resample_poly
N, es, hz, ppm, seed, lev, out = int(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6]), sys.argv[7]
B = os.path.dirname(os.path.abspath(__file__)) + "/../../build/opv-cxx-demod/bin"; r = np.random.default_rng(seed)
F = [bytes.fromhex("00004b13d106bbaadd000000") + r.integers(0, 256, 122, dtype=np.uint8).tobytes() for _ in range(N)]
x = np.frombuffer(subprocess.run([B + "/opv-mod", "-R", "-P"], input=b"".join(F), capture_output=True, check=True).stdout, np.int16).reshape(-1, 2) / 32760
x = x[:, 0] + 1j * x[:, 1]
t = np.arange(int((len(x) - 41) / (1 + ppm * 1e-6))) * (1 + ppm * 1e-6) + r.uniform(0, 40); t = t[t < len(x) - 2]; i = t.astype(int)
y = (x[i] * (1 - t + i) + x[i + 1] * (t - i)) * np.exp(2j * np.pi * (hz / 2.168e6 * t + r.uniform()))
y = resample_poly(np.concatenate([np.zeros(r.integers(20000, 110000)), y, np.zeros(9000)]), 8, 5)
y = y + 10 ** (-es / 20) * 32 ** .5 * (r.standard_normal(len(y)) + 1j * r.standard_normal(len(y)))         # 64 samples per symbol
z = y * 1j ** (np.arange(len(y)) % 4) * lev + 40 - 25j
o = np.clip(np.rint(np.stack([z.real, z.imag], 1)), -2048, 2047).astype(np.int16); o.tofile(out + ".i16"); open(out + ".ref", "w").write("".join(f.hex().upper() + "\n" for f in F))
print(f"{len(o)} samples, {(abs(o) >= 2047).mean() * 100:.3f} % clipped")
