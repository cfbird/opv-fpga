#!/bin/bash
# Timing of the finished B210 design as it is used, with one channel: radio_clk is the converter's clock, inverted.  check_timing.sh FOLDER_WITH_b200.ncd [MHz]      needs ISE's trce in the path
# ISE by itself follows only the half-speed branch of the clock switch; here that branch gets the period and phase of the other one.
set -e; D=$(realpath "$1"); O=$D/single_channel; mkdir -p "$O"; cp "$D/b200.ncd" "$O/"
python3 - "$D/b200.pcf" "$O/b200.pcf" "${2:-56}" <<'PY'
import re, sys
s = open(sys.argv[1]).read(); h = int(5e5 / float(sys.argv[3]))      # half a period in whole picoseconds
def swap(name, new, need=1):
    global s; s, n = re.subn(name + r' = (PERIOD|MAXDELAY) .*?;', lambda _: new, s, flags=re.S); assert n >= need, name
swap("TS_codec_data_clk_p", f'TS_codec_data_clk_p = PERIOD TIMEGRP "codec_data_clk_p" {2 * h} ps HIGH 50%;')
swap("TS_b200_io_i0_mimo_clk_unbuf", f'TS_b200_io_i0_mimo_clk_unbuf = PERIOD TIMEGRP "b200_io_i0_mimo_clk_unbuf" TS_codec_data_clk_p PHASE {h} ps HIGH 50%;')
swap("TS_radio_clk_single", "", 0); s = s.replace("PHASE 8.138 ns", f"PHASE {h} ps")
# the choice between one and two channels does not change while samples flow: paths from there do not count
i = s.index("TS_codec_data_clk_p = PERIOD"); s = s[:i] + 'TIMEGRP mimo_static = BEL "b200_io_i0/mimo_sync";\nPATH TS_mimo_static_path = FROM TIMEGRP "mimo_static";\nPATH "TS_mimo_static_path" TIG;\n' + s[i:]; open(sys.argv[2], "w").write(s)
PY
cd "$O"; trce -intstyle silent -v 10 -s 3 -n 10 -fastpaths -o t.twr b200.ncd b200.pcf > log.txt 2>&1 || { tail -5 log.txt; exit 1; }
R=$(grep -A9 "constraint: TS_b200_io_i0_mimo_clk_unbuf" t.twr); N=$(echo "$R" | sed -n 's/^ *\([0-9]*\) paths analyzed.*/\1/p'); echo "single channel, ${2:-56} MHz: $N paths of radio_clk,$(echo "$R" | grep Minimum) $(grep 'Timing errors:' t.twr)"
[ "$N" -gt 1000000 ] && grep -q "Timing errors: 0 " t.twr
