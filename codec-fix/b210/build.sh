#!/bin/bash
# Build the stock B210 image plus the Opulent Voice frame decoder.  Result: build/usrp_b210_opv.bin
# Nothing is flashed: UHD loads it over USB when given fpga=<file>; unplugging the radio clears it.
set -e; P=$(realpath "$(dirname "$0")/../.."); mkdir -p "$P/build"; T=$(realpath "${1:-$HOME/uhd_b210_opv}"); D=$T/fpga/usrp3/top/b200; set --
git -C "$T" checkout -q -- fpga; git -C "$T" apply "$P/codec-fix/b210/uhd-v4.9.0.1.patch"
rm -rf "$D/opv" "$D/build" "$D/build-B210";   # never reuse an earlier result
mkdir -p "$D/opv"
for f in "$P/build/fix/viterbi_decoder_k7_soft.vhd" "$P/codec-fix/b210/opv_frame_dec.vhd"; do iconv -f utf-8 -t ascii//TRANSLIT "$f" > "$D/opv/$(basename "$f")"; done   # XST wants plain ASCII
sed -i 's|^\$(COREGEN_DSP_SRCS)$|$(COREGEN_DSP_SRCS) \\\n$(abspath $(wildcard opv/*.vhd))|' "$D/Makefile.b200.inc"
sed -i 's|^"Register Duplication" TRUE$|"Register Duplication" TRUE \\\n"Starting Placer Cost Table (1-100)" '${SEED:-1}'|' "$D/Makefile.b200.inc"      # another SEED= places everything differently, if the timing is not met
source "${XILINX_SETTINGS:-$HOME/Xilinx/14.7/ISE_DS/settings64.sh}" >/dev/null
[ -f "$P/boards/b210/local.sh" ] && source "$P/boards/b210/local.sh"     # your own ISE settings, if any
make -C "$D" B210; rm -f "$P"/build/usrp_b210_opv.*
for x in bin rpt twr syr; do cp "$D/build/usrp_b210_fpga.$x" "$P/build/usrp_b210_opv.$x"; done
grep -q "opv_frame_dec" "$P/build/usrp_b210_opv.syr" || { mv "$P/build/usrp_b210_opv.bin" "$P/build/usrp_b210_opv.NO_DECODER.bin"; echo "the decoder is not in this image"; exit 1; }
if ! grep -q "All constraints were met" "$P/build/usrp_b210_opv.twr"; then mv "$P/build/usrp_b210_opv.bin" "$P/build/usrp_b210_opv.TIMING_FAILED.bin"; grep -E "Timing errors:|constraints? not met" "$P/build/usrp_b210_opv.twr" | tail -3; exit 1; fi
"$P/boards/b210/check_timing.sh" "$D/build-B210" 56 || { mv "$P/build/usrp_b210_opv.bin" "$P/build/usrp_b210_opv.TIMING_FAILED.bin"; exit 1; }      # ISE's own report covers the receiver's clock only partly
echo "timing met"; grep -E 'Slice LUTs|occupied Slices|RAMB16|DSP48' "$P/build/usrp_b210_opv.rpt" | head
