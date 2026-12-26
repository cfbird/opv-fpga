#!/usr/bin/env python3
"""Compares the output of tb_bladerf with the models; called by sim.sh."""
import re, struct, sys
import numpy as np
m, n = int(sys.argv[1]), sys.argv[2]
out = open(f"{n}.{m}.out").read().split("\n"); reg = {int(l[1]): int(l[3:], 16) for l in out if re.match(r"R\d [0-9A-F]{8}$", l)}
fix = open(f"{n}.fix14" if m == 0 else f"{n}.fix").read().split()
log = open(f"{n}.fix14log" if m == 0 else f"{n}.fixlog").read(); sums = re.search(r"([0-9A-F]{8})\s?([0-9A-F]{8})\s*$", log.strip())
bad = []
if m in (1, 2): w = np.array([int(l, 16) for l in open(f"{n}.{m}.words").read().split()], dtype=np.uint32)
if m == 1:
    d = np.fromfile(n + ".dec", np.uint32); k = min(len(w), len(d)); e = int((w[:k] != d[:k]).sum()); res = f"filtered samples: {k} compared, {e} different"; bad = [e] if e or k < len(d) - 20 else []
elif m == 2:
    fr, i = [], 0
    while i < len(w):
        if w[i] == 0x4F505631: fr.append((int(w[i + 1]), int(w[i + 2]), int(w[i + 3]), w[i + 4:i + 38].astype("<u4").tobytes()[:134].hex().upper())); i += 38
        elif w[i] == 0: i += 1
        else: bad.append(i); i += 1
    if [f[3] for f in fr] != fix or [f[0] for f in fr] != list(range(1, len(fr) + 1)): bad.append("frames")
    res = f"frames in the stream: {len(fr)}, model {len(fix)}, numbers {[f[0] for f in fr]}, flags {[hex(f[1]) for f in fr]}, carrier {[round((f[2] - (f[2] >> 31 << 32)) * 433600 / 2**32) for f in fr]} Hz"
else:
    fr = [l for l in out if re.match(r"[0-9A-F]{268}$", l)]; res = f"frames through the registers: {len(fr)}, model {len(fix)}"; bad = [] if fr == fix else ["frames"]
s = f"{reg.get(5, 0):08X}{reg.get(4, 0):08X}"; ms = sums[1] + sums[2] if sums else "?"
if s != ms: bad.append("checksums")
print(f"mode {m}: {'OK ' if not bad else 'WRONG ' + str(bad[:5])} {res}; checksums {s} model {ms}; delivered {reg.get(2)}, samples {reg.get(6)}, flags {reg.get(1, 0):#x}"); sys.exit(bool(bad))
