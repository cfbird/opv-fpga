#!/bin/bash
# Build Nuand's standard x40 image plus the compact Opulent Voice receiver.  Result: build/hostedx40_opvrx.rbf
#   build.sh [bladeRF clone, default ~/bladerf_opv; at 35174c3 with submodules; use one made only for this: changes in its hdl/ folder are discarded]
# Nothing is flashed: the host program loads the image over USB, and unplugging the radio clears it.
set -e; P=$(realpath "$(dirname "$0")/../.."); T=$(realpath "${1:-$HOME/bladerf_opv}"); Q=${QUARTUS_DIR:-$HOME/intelFPGA_lite/23.1std}; B=$P/boards/bladerf-x40; V=$T/hdl/fpga/platforms/bladerf/vhdl; mkdir -p "$P/build"
git -C "$T" checkout -q 35174c3 -- hdl/fpga/platforms/bladerf; git -C "$T" reset -q; git -C "$T" apply "$B/bladeRF-35174c3.patch"
rm -rf "$V/opv"; mkdir "$V/opv"; cp "$P"/rtl/rx_*.vhd "$B"/opv_*.vhd "$V/opv/"
# clock for the receiver: Nuand's 38.4 -> 80 MHz generator with another ratio, 38.4 * 3/2 = 57.6 MHz
sed -E 's/\bENTITY pll\b/ENTITY opv_pll/I; s/\bEND pll;/END opv_pll;/I; s/\bOF pll IS/OF opv_pll IS/I; s/(clk0_divide_by => )12/\12/; s/(clk0_multiply_by => )25/\13/; s/CBX_MODULE_PREFIX=pll/CBX_MODULE_PREFIX=opv_pll/' "$T/hdl/fpga/ip/altera/pll/pll.vhd" > "$V/opv/opv_pll.vhd"
[ "$(grep -cE 'ENTITY opv_pll IS|clk0_divide_by => 2,|clk0_multiply_by => 3,' "$V/opv/opv_pll.vhd")" = 3 ] || { echo "clock generator not as expected"; exit 1; }
cd "$T/hdl/quartus"; rm -rf work; mark=$(mktemp); O=$P/build/hostedx40_opvrx; rm -f "$O".*
"$Q/nios2eds/nios2_command_shell.sh" ./build_bladerf.sh -b bladeRF -s 40 -r hosted > "$O.log" 2>&1 || { grep -E '^\s*Error' "$O.log" | head; echo "build failed, see $O.log"; exit 1; }
D=$(find . -maxdepth 1 -name 'hostedx40-*' -newer "$mark" | sort | tail -1); rm -f "$mark"; [ -n "$D" ] || { echo "no result"; exit 1; }
for x in rbf fit.rpt sta.rpt fit.summary sta.summary; do cp "$D/hostedx40.$x" "$O.$x"; done
grep -q "opv_rx_bladerf:U_opv_rx" "$O.fit.rpt" || { mv "$O.rbf" "$O.NO_RECEIVER.rbf"; echo "the receiver is not in this image"; exit 1; }
if grep -qE '^Slack : -' "$O.sta.summary" || ! grep -q 'U_opv_pll' "$O.sta.summary"; then mv "$O.rbf" "$O.TIMING_FAILED.rbf"; echo "timing not met:"; paste - - - - < "$O.sta.summary" | grep -E 'Slack : -' | cut -c1-160; exit 1; fi
echo "timing met"; grep -E 'logic elements|memory bits|Multiplier' "$O.fit.summary"; grep -m1 -E '^; M9Ks' "$O.fit.rpt"
