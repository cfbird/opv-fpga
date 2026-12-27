# Compact Opulent Voice receiver

I/Q in at 8 samples per symbol (433.6 kS/s), 134-byte frames out, all in the FPGA. The VHDL is our own and contains no ORI code. How to run it: [the README](../README.md).

## Files

- `model/fix.cpp`: whole-number model, the reference. The VHDL in `rtl/` gives the same numbers, bit for bit.
- `rtl/`: `rx_demod` (gain, carrier, interpolation, correlators, loops), `rx_acq` (squaring, two FFTs, offset and timing), `rx_frame` (sync, ring memory, Viterbi, output), `rx_rom` (sine table), `rx_core` (top).
- `sim/run.sh FILE.i16 [clocks per sample]`: the VHDL in GHDL against the model.
- `model/`: also `model.cpp` (first floating-point study), `rx_rate.cpp` (the patched C++ receiver at any sample rate) and `gen.py`, `sweep.py`, `first.py`, `rate_test.py` (test signals and comparisons).
- `boards/b210/`: `opv_rx_b210.vhd` connects the receiver to the B210's samples and user registers; `opv_b210_rx.cpp` is the host program (receive only).
- `boards/bladerf-x40/`: `opv_rx_bladerf.vhd` connects the receiver to the bladeRF's samples, sample stream and registers; `opv_decim.vhd` is the input filter; `opv_bladerf_rx.cpp` is the host program (receive only). `taps.py` makes the filter's coefficients, `decim.cpp` is its model, `gen8.py` makes test signals, `sim.sh` runs it all in GHDL against the models.

## How it works

1. Every 20 ms: add sample pairs, square, shift each tone's line to 0 Hz, sum by 4, 2048-point FFT, strongest pair within +-5 kHz. Gives offset (13.2 Hz steps) and symbol timing. Used 128 symbols later.
2. Remove the offset, interpolate on a straight line to 8 points per symbol, correlate with both tones in half-symbol sums. Early, on-time and late windows share those sums.
3. Timing loop, two carrier loops, both bit-parity streams into a 4096-symbol ring.
4. Sync search on both streams, measured against the stronger one. Up to 16 candidates. A frame starts a lock only if it decodes with agreement >= 0.871.
5. Serial tail-biting Viterbi, about 84,000 clocks per frame.

Needs about 128 clocks per sample: 55.5008 MHz. One multiplier in the demodulator, five in the acquisition.

## Size (XST estimate, Spartan-6)

6,507 LUTs, 3,364 registers, 23 block RAMs, 10 DSP48, 89 MHz.

Whole B210 image with the stock radio (two channels): 44,149 LUTs (47%), 162 of 180 DSP48, timing met at 61.44 MHz constraints.

## On the bladeRF x40

1. The radio runs at 3468.8 kS/s and is tuned 867.2 kHz below the signal, which then sits at a quarter of the sample rate, clear of the radio's DC spike.
2. A 112-tap filter with rotated coefficients moves the signal to 0 Hz and divides the rate by 8, to 433.6 kS/s, without a separate mixer. Ripple 0.004 dB up to 130 kHz, at least 89 dB down where other signals would fold onto the wanted one.
3. The receiver runs at 57.6 MHz (38.4 MHz x 3/2), 132.8 clocks per sample.
4. Control goes through the registers of the expansion port, whose pins stay inputs. Decoded frames travel in the normal sample stream, 38 words each, because reading them through registers would be slow.

Size of the whole image, with Nuand's radio functions: 23,710 of 39,600 logic elements, 112 of 126 M9K memory blocks, 37 of 232 9-bit multipliers. Nuand's image alone: 12,224, 95 and 16. To make room, the transmit sample buffer went from 16,384 to 4,096 samples. Timing met, with 0.275 ns to spare on the receiver's clock.

## Proof

- Simulation: 8 cases (clean, 3 dB, 2 dB, near-silent, clipped, two off-air, one with a dropout; one at real speed, 128 clocks per sample): every soft value, estimate, decode and frame equals `fix.cpp`.
- B210 hardware, same 8 cases sent through user registers: frames and both checksums equal the model.
- B210 hardware, 29 off-air recordings (1,483 frames): every frame equal. One checksum differed at first: an estimate fell between the end of a frame and the end of its decoding, when the chip does not know yet that it is locked. `fix.cpp late=47` imitates the delay of the test mode and gives the chip's checksums for all 29. At real speed it is about 656 samples; the number of clean frames stays the same (1395).
- Both B210 images built again on 2026-12-27 with a rule for the receiver's clock (see README, Timing): the same frames and checksums on the 29 recordings as before, and the decoder-only image gives the same 600 simulated and 7 damaged frames as the VHDL simulation.
- B210 live, receive only, 925.5 MHz, 30 s without a transmitter: no samples lost, no false signal.
- Over the air, 2026-12-25: 18 short bursts from a bladeRF x40, 3 m away. The results are in [the README](../README.md). In every run the chip and `fix.cpp` gave the same frames, and no samples were lost.
- Over the air, 2026-12-27, with the image built that day: one transmission of six bursts from the bladeRF x40 at falling strength. 250 of 250 frames down to about 4 dB Es/N0, 2 of 50 at about 0.5 dB, again the same frames as `fix.cpp`.
- At B210 receive gain 28 and below the signal was under the noise. The B210's own noise doubles between gain 34 and 28, with the stock image too.
- A 915 MHz band filter on the B210 did not help here: phone and TV signals fell by 24 to 34 dB, but they had not been overloading the radio, and the wanted signal fell by 3.7 dB (part of that may be the antenna having moved).
- bladeRF x40, model: over 200 frames per noise level (Es/N0 1 to 6 dB) the path with the extra filter gets the same number of frames as the B210 path within 4. No false frame in 120 s of noise.
- bladeRF x40, simulation, one test signal of two frames at 6 dB: all 70,823 filtered samples equal the model, and so do the frames, read from the sample stream or from registers.
- bladeRF x40, hardware: the same signal sent through registers into the filter, and into the receiver directly, gives the frames and checksums of the model. Receiving for 60 s without a transmitter: no samples lost, no false frame.
- bladeRF x40, over the air, 2026-12-26: three bursts from a B210, results in [the README](../README.md). No samples lost.
- Input level (B210): no loss down to a signal of about 2 steps; noise at receive gain 40 is 4.2 steps rms. Use gain 50 to 60.

## Against the patched C++ receiver

29 off-air recordings, clean frames: C++ at 40 samples/symbol 1394, C++ at 8 1414, this 1395 (1393 to 1408 for different start delays, no trend).
Simulated, 200 frames: equal down to 3 dB Es/N0; at 2.5 dB 192 against 195, at 2 dB 161 against 156, at 1.5 dB 69 against 76.
First frame after a preamble, 24 bursts each: equal within 1.

## Mistakes found on the way

- Summing by 8 before the FFT aliases the preamble's other lines: wrong offset, first frame lost. Sum by 4.
- Agreement must count the 96 extra Viterbi steps in the metric but not in the weight, else a lock one symbol off can pass.
- Sync matches must be measured against the stronger stream, else the weak one floods the candidate list.
- With almost no input, rounding looked like a signal: a minimum energy is now required.
- A frame shifted by 8, 16, 24, 128, 136 or 144 symbols nearly is a codeword and passes: three frames without a sync word now end the lock.

## Limits

- No sample buffer: the first 25 to 45 ms of a transmission are lost. Send a preamble frame first.
- False signal on noise about once in two hours (calculated); harmless, since a frame must still decode.
- No postamble handling yet.
