// Whole-number model of opv_decim.vhd: shifts the signal at +867.2 kHz (a quarter of the sample rate) to zero, filters, keeps every 8th sample.
// stdin: 16-bit IQ (12-bit values) at 3468.8 kS/s.   stdout: 16-bit IQ at 433.6 kS/s, the input of rx_fix raw=1.
#include <cstdint>
#include <cstdio>
#include "taps.h"
int main()
{
    int64_t xi[128] = {0}, xq[128] = {0}; int16_t v[2]; unsigned n = 0;
    while (fread(v, 4, 1, stdin) == 1) {
        xi[n & 127] = v[0]; xq[n & 127] = v[1];
        if ((n & 7) == 7) {
            int64_t a = 0, b = 0;
            for (int k = 0; k < NTAPS; ++k) {           // times j^k
                const int64_t i = xi[(n - k) & 127], q = xq[(n - k) & 127];
                switch (k & 3) { case 0: a += TAPS[k] * i; b += TAPS[k] * q; break; case 1: a -= TAPS[k] * q; b += TAPS[k] * i; break;
                                 case 2: a -= TAPS[k] * i; b -= TAPS[k] * q; break; default: a += TAPS[k] * q; b -= TAPS[k] * i; }
            }
            auto out = [](int64_t x) { x = (x + 8192) >> 14; return int16_t(x > 32767 ? 32767 : x < -32768 ? -32768 : x); };
            v[0] = out(a); v[1] = out(b); fwrite(v, 4, 1, stdout);
        }
        ++n;
    }
}
