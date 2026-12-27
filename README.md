# opv-fpga

An [Opulent Voice](https://github.com/OpenResearchInstitute) receiver in VHDL, small enough to sit beside the normal radio functions in an SDR's FPGA. Radio samples go in, decoded 134-byte frames come out.

**Status:** works on a USRP B210 and a bladeRF x40, over one 3 m indoor radio path at 925.5 MHz. Longer distances have not been tried. This is an independent hobby project, not an ORI release.

The software side, for any SoapySDR radio, is in [opv-soapy](https://github.com/cfbird/opv-soapy).

## Contents

| Path | What it is |
|---|---|
| `rtl/` | the receiver, not tied to any board |
| `sim/` | runs the VHDL in GHDL and compares it with the model, bit for bit |
| `model/` | whole-number reference model in C++, test signals and comparisons |
| `boards/b210/` | B210 image and host program |
| `boards/bladerf-x40/` | bladeRF x40 image, its input filter, and host program |
| `codec-fix/` | a separate fix that makes ORI's VHDL frame codec work with their C++ modem |
| `docs/DESIGN.md` | how the receiver works, how it was checked and what it cannot do |

## Receiver

| | |
|---|---|
| Input | 16-bit I/Q, 8 samples per symbol (433.6 kS/s) |
| Clock | 128 clocks per sample (55.5 MHz) |
| Size on a Spartan-6 | 6,507 LUTs, 3,364 registers, 23 block RAMs, 10 DSP48 (synthesis estimate) |
| Finds by itself | carrier offset up to about ±5 kHz, symbol timing, signal level |

Received over the air by the B210: bladeRF x40 to B210, 3 m apart indoors, bladeRF at its minimum transmit gain except where noted.

| B210 receive gain | Voice frames received exactly | Patched C++ receiver on the same samples |
|---|---|---|
| 50 (some bursts at transmit gain 24 and 30) | 300 of 300 | 300 |
| 40 | 100 of 100 | 100 |
| 34 | 96 of 100 | 96 |
| 28 | 0 of 100 | 0 |

The present image (built 2026-12-27, see Timing), same direction, one transmission of six bursts of 50 frames at falling strength, B210 receive gain 60, 915 MHz band filter on its input, bladeRF transmit gain 30 with an attenuator:

| Strength sent | Es/N0 measured | Frames received exactly |
|---|---|---|
| full, twice | 26 dB | 100 of 100 |
| -10 dB | 16 dB | 50 of 50 |
| -16 dB | 8 dB | 50 of 50 |
| -20 dB | 4 dB | 50 of 50 |
| -24 dB | about 0.5 dB | 2 of 50 (7 more came out damaged) |

The chip and `fix.cpp` gave the same frames, and no samples were lost.

Received over the air by the bladeRF x40: B210 to bladeRF, about 3 m apart indoors, bladeRF receive gain 40, 915 MHz band filter on its input. One burst of 50 frames each:

| B210 transmit gain | Frames received exactly |
|---|---|
| 40 | 50 of 50 |
| 30 | 49 of 50 (the other had 6 wrong bits) |
| 20 | 0 of 50 |

In simulation it matches the patched C++ receiver down to 3 dB Es/N0 and stays close below that. The start of a transmission (up to about 45 ms) is lost, so send a preamble frame first.

### Try it without a radio

Needs GHDL, a C++17 compiler, Python 3, numpy and scipy.

    ./get-ori.sh
    g++ -std=c++17 -O2 model/fix.cpp -o build/rx_fix
    python3 model/gen.py 4 5 -3000 10 1 build/t1     # 4 frames, Es/N0 5 dB, -3000 Hz, 10 ppm, seed 1
    build/rx_fix < build/t1.iq                       # the model; compare with build/t1.ref
    sim/run.sh build/t1.i16                          # the VHDL against the model; takes several minutes

### On a B210

The image is the stock UHD 4.9.0.1 image plus the receiver, so the radio keeps working as usual. Building needs Xilinx ISE 14.7 with a licence for the XC6SLX150, and takes about half an hour.

    git clone --branch v4.9.0.1 https://github.com/EttusResearch/uhd.git ~/uhd_b210_opv
    boards/b210/build.sh ~/uhd_b210_opv              # gives build/usrp_b210_opvrx.bin
    g++ -O2 -std=c++17 boards/b210/opv_b210_rx.cpp -o build/opv_b210_rx -luhd
    build/opv_b210_rx build/usrp_b210_opvrx.bin test < build/t1.i16
    build/opv_b210_rx build/usrp_b210_opvrx.bin live 925.5e6 50 30 TX/RX

- **Use a UHD clone made only for this.** The build script discards any changes under its `fpga/` folder.
- `test` sends the samples through UHD's user registers. No radio signal is involved.
- `live` only receives. This program never transmits.
- Nothing is flashed. UHD loads the image over USB, and unplugging the radio clears it.
- ISE settings of your own (licence file and so on) can go in `boards/b210/local.sh`.
- **Timing:** Ettus' constraint file lets ISE check the receiver's clock only at 30.72 MHz, half of what the radio uses with one channel. The patch adds the missing rule, and `check_timing.sh` checks the finished image for one channel at 56 MHz: no errors, slowest path 17.2 ns (58 MHz); the receiver runs at 55.5 MHz. If a build misses it, `SEED=2` (up to 100) places everything differently. The B210 results by receive gain above are from the image before this rule, those by strength from the one with it; on the 29 recordings described in `docs/DESIGN.md`, both images give the same frames and checksums.

### On a bladeRF x40

The image is Nuand's standard x40 image plus the receiver. It needs Quartus Prime Lite 23.1.1 (free) with Cyclone IV support, and takes about 6 minutes to build. This is for the first bladeRF (x40), not the bladeRF 2.0 micro.

    git clone https://github.com/Nuand/bladeRF.git ~/bladerf_opv
    git -C ~/bladerf_opv checkout 35174c3
    git -C ~/bladerf_opv submodule update --init
    boards/bladerf-x40/build.sh ~/bladerf_opv        # gives build/hostedx40_opvrx.rbf
    g++ -O2 -std=c++17 boards/bladerf-x40/opv_bladerf_rx.cpp -o build/opv_bladerf_rx -lbladeRF
    build/opv_bladerf_rx build/hostedx40_opvrx.rbf info
    build/opv_bladerf_rx - test < build/t1.i16       # "-" keeps the image that is loaded
    build/opv_bladerf_rx - live 925.5e6 40 30        # frequency, gain, seconds (0: until Ctrl-C)

- **Use a bladeRF clone made only for this.** The build script discards any changes under its `hdl/fpga/platforms/bladerf/` folder.
- Quartus is expected in `~/intelFPGA_lite/23.1std`; set `QUARTUS_DIR` if it is somewhere else.
- `test` sends the samples through registers. No radio signal is involved.
- `live` only receives. This program never transmits.
- USB 2 is fast enough: the image sends 1.7 MB/s.
- Nothing is flashed. The image is loaded over USB, and unplugging the radio clears it.
- Two things differ from Nuand's image: the transmit sample buffer is four times smaller, and expansion boards (XB-100, XB-200, XB-300) do not work.

## Codec fix for ORI's VHDL

`conv_encoder_k7.vhd` and `viterbi_decoder_k7_soft.vhd` in ORI's `pluto_msk` use other generators than ORI's C++ modem (174/155 instead of 171/133) and start from zero instead of tail-biting. The VHDL decodes its own frames, so its own tests pass, but the two do not understand each other. Reported as [pluto_msk issue 41](https://github.com/OpenResearchInstitute/pluto_msk/issues/41). The fix is `codec-fix/opv-hdl-171-133-tailbiting.patch`. The receiver above does not use this code.

Frames decoded correctly, simulated:

| Test | ORI's VHDL | generators fixed | full fix |
|---|---|---|---|
| no noise, C++ to VHDL, 96 frames | 0 | 35 | 96 |
| no noise, VHDL to C++, 96 frames | 0 | 27 | 96 |
| Es/N0 2 dB, C++ to VHDL, 200 frames | 0 | 87 | 200 |
| Es/N0 1 dB | 0 | 84 | 200 |
| Es/N0 0 dB | 0 | 68 | 175 (the C++ decoder: 175) |

The fix costs 6,336 more clocks per frame and 6,144 more bits of memory. On a B210 the fixed decoder gave the same result as the C++ decoder on 1,468 of 1,475 frames recorded off the air. The other 7 were damaged frames, on which the two decoders differ by a few bits.

Not covered: ORI's VHDL demodulator, timing and sync, Vivado, and Pluto hardware.

To repeat the simulation, after `get-ori.sh`:

    python3 codec-fix/mkfix.py                       # writes the changed files to build/
    g++ -std=c++17 -O2 -DWITH_DEC -Ibuild/opv-cxx-demod/src codec-fix/vec.cpp -o build/vec
    codec-fix/run.sh build/vec 96 100                # 96 frames, no noise

`codec-fix/b210/` has a B210 image with only this decoder, and a program that feeds it. It is checked for 56 MHz in the same way as the receiver's image, and runs at that speed unless told otherwise.

## Licence

GPL-3.0. Changes to other projects keep those projects' licences:

- `codec-fix/opv-hdl-171-133-tailbiting.patch`, `codec-fix/mkfix.py` and the files they produce: ORI `pluto_msk`, CERN-OHL-W-2.0.
- `patches/`: ORI `opv-cxx-demod`, GPL-3.0.
- `boards/b210/*.patch` and `codec-fix/b210/*.patch`: Ettus Research UHD, LGPL-3.0-or-later.
- `boards/bladerf-x40/*.patch`: Nuand bladeRF, copyright (c) 2013 Nuand LLC, MIT.
