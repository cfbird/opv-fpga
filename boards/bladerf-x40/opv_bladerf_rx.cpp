// The compact Opulent Voice receiver in the bladeRF x40's FPGA.  This program never transmits.
//   opv_bladerf_rx IMAGE info                              load the image ("-": keep the one that is loaded) and show the receiver's registers
//   opv_bladerf_rx IMAGE test   < samples.i16              16-bit IQ, 8 samples/symbol, through the registers into the receiver: no radio involved (lowest two bits are dropped)
//   opv_bladerf_rx IMAGE filter < samples.i16              12-bit IQ at 3468.8 kS/s from gen8.py, through the registers into the input filter
//   opv_bladerf_rx IMAGE live FREQ GAIN SECONDS            receive, frames in hex on stdout; 0 seconds: until stopped with Ctrl-C
//   opv_bladerf_rx IMAGE samples FREQ GAIN SECONDS FILE    save the filtered samples, 16-bit IQ at 433.6 kS/s, as the receiver sees them (input for rx_fix raw=1)
// DEVICE=... in the environment picks a radio, for example "*:serial=1234".
#include <libbladeRF.h>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
static bladerf* dev; static uint32_t tog = 0; static volatile sig_atomic_t halt = 0;
static void ck(int s, const char* what) { if (s) { fprintf(stderr, "%s: %s\n", what, bladerf_strerror(s)); if (dev) bladerf_close(dev); exit(1); } }
static void cmd(unsigned c, uint32_t v) { tog ^= 0x80000000u; ck(bladerf_expansion_gpio_write(dev, tog | c << 28 | (v & 0x0FFFFFFF)), "register write"); }
static uint32_t rd(unsigned a) { cmd(0, a); uint32_t x; ck(bladerf_expansion_gpio_read(dev, &x), "register read"); return x; }
static const double t0 = std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
static double secs() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count() - t0; }
static void put(const uint8_t* p) { for (int i = 0; i < 134; ++i) printf("%02X", p[i]); puts(""); fflush(stdout); }
static void show(uint32_t fl, uint32_t car, uint32_t n) { fprintf(stderr, "%.1f s: frames %u, tracking %u, locked %u, samples lost %u, gain shift %u, carrier %+.0f Hz\n", secs(), n, fl & 1, fl >> 1 & 1, fl >> 2 & 1, fl >> 8 & 15, (int32_t)car * 433600.0 / 4294967296.0); }
int main(int c, char** v)
{
    if (c < 3) { fprintf(stderr, "usage: see the first lines of the source\n"); return 2; }
    const std::string mode = v[2]; const bool live = mode == "live", samp = mode == "samples"; if ((live && c < 6) || (samp && c < 7)) return 2;
    ck(bladerf_open(&dev, getenv("DEVICE")), "open");
    if (strcmp(v[1], "-")) ck(bladerf_load_fpga(dev, v[1]), "load image");
    uint32_t cur; ck(bladerf_expansion_gpio_read(dev, &cur), "register read"); cmd(0, 0); cmd(0, 0); const uint32_t id = rd(0);        // two writes: the first may repeat what is there
    if (id >> 8 != 0x4F5056) { fprintf(stderr, "this image has no receiver (read %08x)\n", id); bladerf_close(dev); return 1; }
    fprintf(stderr, "receiver version %u, USB %s\n", id & 255, bladerf_device_speed(dev) == BLADERF_DEVICE_SPEED_SUPER ? "3" : "2");
    auto status = [&] { const uint32_t f = rd(1), n = rd(2); show(f, rd(3), n); return n; };
    if (mode == "info") { status(); const double a = secs(); for (int i = 0; i < 500; ++i) rd(2); fprintf(stderr, "samples taken %u; %.0f register reads per second\n", rd(6), 500 / (secs() - a)); }
    else if (mode == "test" || mode == "filter") {
        const bool f = mode == "filter"; int16_t q[2]; long n = 0; int idle = 0; uint32_t seen = 0; cmd(1, 3);
        auto frames = [&] { const uint32_t k = rd(2); if (k - seen > 3) { fprintf(stderr, "%u frames missed\n", k - seen - 3); seen = k - 3; }
            while (seen != k) { ++seen; uint8_t b[136]; for (int w = 0; w < 34; ++w) { const uint32_t x = rd(256 + 64 * (seen & 3) + w); memcpy(b + 4 * w, &x, 4); } put(b); } };
        while (idle < (f ? 32000 : 4000)) { if (fread(q, 4, 1, stdin) != 1) { q[0] = q[1] = 0; ++idle; } const int s = f ? 0 : 2; cmd(f ? 2 : 3, uint32_t(q[0] >> s & 16383) << 14 | uint32_t(q[1] >> s & 16383)); if (++n % (f ? 32000 : 4000) == 0) frames(); }
        for (int i = 0; i < 50; ++i) rd(1);
        frames(); status(); const uint32_t h2 = rd(5), h1 = rd(4); fprintf(stderr, "checksums %08X%08X\n%ld samples in %.1f s, receiver took %u\n", h2, h1, n, secs(), rd(6)); cmd(1, 1);
    } else if (live || samp) {
        const double freq = atof(v[3]), T = atof(v[5]); const int gain = atoi(v[4]); const bladerf_channel ch = BLADERF_CHANNEL_RX(0);
        bladerf_rational_rate rr = {3468800, 0, 1}, ra; ck(bladerf_set_rational_sample_rate(dev, ch, &rr, &ra), "sample rate"); if (ra.integer != 3468800 || (ra.den && std::fabs(double(ra.num) / ra.den) > 20)) { fprintf(stderr, "sample rate is %llu, not 3468800\n", (unsigned long long)ra.integer); bladerf_close(dev); return 1; }
        bladerf_bandwidth bw; bladerf_frequency f; bladerf_gain g; ck(bladerf_set_bandwidth(dev, ch, 2500000, &bw), "bandwidth"); ck(bladerf_set_frequency(dev, ch, (bladerf_frequency)std::llround(freq - 867200)), "frequency"); ck(bladerf_get_frequency(dev, ch, &f), "frequency");
        bladerf_set_gain_mode(dev, ch, BLADERF_GAIN_MGC); ck(bladerf_set_gain(dev, ch, gain), "gain"); ck(bladerf_get_gain(dev, ch, &g), "gain"); fprintf(stderr, "radio at %.6f MHz for a signal at %.6f MHz, gain %d, bandwidth %.1f MHz\n", f / 1e6, freq / 1e6, g, bw / 1e6);
        ck(bladerf_sync_config(dev, BLADERF_RX_X1, BLADERF_FORMAT_SC16_Q11, 32, 2048, 8, 2000), "stream"); cmd(1, live ? 9 : 5); ck(bladerf_enable_module(dev, ch, true), "enable receive");
        FILE* fo = samp ? fopen(v[6], "wb") : nullptr; std::vector<uint32_t> b(2048); uint32_t fr[38]; int k = 0; uint32_t last = 0, got = 0, missed = 0; long words = 0, odd = 0; const double begin = secs(); double next = 1; int st = 0;
        for (int s : {SIGINT, SIGTERM}) signal(s, [](int) { halt = 1; });
        while (!halt && (T <= 0 || secs() - begin < T)) {
            if ((st = bladerf_sync_rx(dev, b.data(), b.size(), nullptr, 2000))) { fprintf(stderr, "receive: %s\n", bladerf_strerror(st)); break; }
            words += b.size(); if (fo) fwrite(b.data(), 4, b.size(), fo);
            if (live) for (uint32_t x : b) {
                if (k == 0) { if (x == 0x4F505631) fr[k++] = x; else if (x) ++odd; continue; }
                fr[k++] = x; if (k == 38) { k = 0; ++got; if (fr[1] != last + 1) missed += fr[1] - last - 1; last = fr[1]; put(reinterpret_cast<uint8_t*>(fr + 4)); }
            }
            if (secs() - begin > next) { status(); next += 5; }
        }
        const double e = secs() - begin; status(); ck(bladerf_enable_module(dev, ch, false), "disable receive"); cmd(1, 0); if (fo) fclose(fo);
        fprintf(stderr, "%ld words in %.1f s (%.1f kS/s, 433.6 expected)", words, e, words / e / 1e3); if (live) fprintf(stderr, "; %u frames, %u missed, %ld words out of place", got, missed, odd); fprintf(stderr, "\n"); if (st) { bladerf_close(dev); return 1; }
    } else { fprintf(stderr, "unknown command %s\n", mode.c_str()); bladerf_close(dev); return 2; }
    bladerf_close(dev);
}
