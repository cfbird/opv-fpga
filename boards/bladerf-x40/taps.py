#!/usr/bin/env python3
"""Input filter for the bladeRF x40: 3468.8 kS/s to 433.6 kS/s.  Writes opv_taps.vhd and taps.h next to this file."""
import os
import numpy as np
from scipy import signal
N, FS = 112, 3468.8                                     # taps, kS/s
h = signal.remez(N, [0, 130, 303.6, FS / 2], [1, 0], weight=[1, 60], fs=FS)
h = np.round(h / h.sum() * 2**18).astype(int)           # gain 16 after the shift by 14: 12-bit samples in, 16-bit samples out
assert (h == h[::-1]).all() and abs(h).max() < 32768
f, H = signal.freqz(h / 2**18, worN=1 << 16, fs=FS); H = 20 * np.log10(np.abs(H) + 1e-15)
print(f"ripple to 130 kHz {np.ptp(H[f <= 130]):.3f} dB, above 303.6 kHz below {H[f >= 303.6].max():.1f} dB, sum of sizes {abs(h).sum() / 2**18:.3f}")
D = os.path.dirname(os.path.abspath(__file__)); rows = [", ".join(map(str, h[i:i + 14])) for i in range(0, N, 14)]
open(D + "/opv_taps.vhd", "w").write("-- Input filter of opv_decim.vhd.  Written by taps.py.\npackage opv_taps is\n  constant NTAPS : natural := %d;\n  type taps_t is array (0 to NTAPS-1) of integer range -32768 to 32767;\n  constant TAPS : taps_t := (\n    %s);\nend package;\n" % (N, ",\n    ".join(rows)))
open(D + "/taps.h", "w").write("// Input filter of opv_decim.vhd.  Written by taps.py.\nstatic const int NTAPS = %d;\nstatic const int TAPS[NTAPS] = {\n    %s};\n" % (N, ",\n    ".join(rows)))
