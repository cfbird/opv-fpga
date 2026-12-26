#!/bin/bash
# sim.sh FILE.i16 [MODES]: the Blade part in GHDL against the models (decim, rx_fix), bit for bit.  FILE: 12-bit IQ at 3468.8 kS/s from gen8.py
# 1 filtered samples in the stream, 2 frames in the stream, 3 samples through the registers into the filter, 0 samples through the registers into the receiver
set -e; F=$(realpath "$1"); M=${2:-1 2 3 0}; cd "$(dirname "$0")/../.."; W=build/ghdl-blade; N=$(basename "$F" .i16); mkdir -p $W; B=boards/bladerf-x40
for f in rtl/rx_{rom,demod,acq,frame,core} $B/opv_{taps,decim,rx_bladerf}; do ghdl -a --std=93 --workdir=$W $f.vhd; done; ghdl -a --std=93 --ieee=synopsys -Wno-hide --workdir=$W $B/tb_bladerf.vhd
{ cat "$F"; head -c 128000 /dev/zero; } | build/decim > $W/$N.dec; build/rx_fix raw=1 sums=1 < $W/$N.dec > $W/$N.fix 2> $W/$N.fixlog
python3 -c "import sys,numpy as np; a=np.fromfile(sys.argv[1],np.int16); (a>>2<<2).tofile(sys.argv[2])" $W/$N.dec $W/$N.dec14; build/rx_fix raw=1 sums=1 < $W/$N.dec14 > $W/$N.fix14 2> $W/$N.fix14log
for m in $M; do ( I=$F; T=64000; [ $m = 0 ] && { I=$W/$N.dec14; T=4000; }
  ghdl -r --std=93 --ieee=synopsys --workdir=$W tb_bladerf -gMODE=$m -gFIN="$I" -gFOUT=$W/$N.$m.words -gTAIL=$T --ieee-asserts=disable > $W/$N.$m.out 2>&1; python3 $B/check.py $m $W/$N ) & done; wait
