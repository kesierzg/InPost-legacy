// The A5 (Cortex-A9) has no hardware integer divide, so clang lowers `/` and `%`
// on ints to calls to ___divsi3 / ___modsi3 / ___udivsi3 / ___umodsi3. The modern
// toolchain's libclang_rt.ios.a armv7 slice no longer carries them, and the iOS
// 10.3 stub SDK only declares them in libgcc_s.1, so rather than bet on where
// iOS 6 exports them we provide them ourselves (qrcodegen and quirc need them).
// Plain shift-and-subtract: no `/` or `%` in here, so this can't recurse into itself.
#include <stdint.h>

static uint32_t udivmod32(uint32_t n, uint32_t d, uint32_t *rem) {
    uint32_t q = 0, r = 0;
    if (d == 0) { if (rem) *rem = 0; return 0; }   // C leaves x/0 undefined; don't trap
    for (int i = 31; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1);
        if (r >= d) { r -= d; q |= (uint32_t)1 << i; }
    }
    if (rem) *rem = r;
    return q;
}

static uint32_t uabs32(int32_t v) { return v < 0 ? (uint32_t)0 - (uint32_t)v : (uint32_t)v; }

__attribute__((used)) uint32_t __udivsi3(uint32_t a, uint32_t b) {
    return udivmod32(a, b, 0);
}

__attribute__((used)) uint32_t __umodsi3(uint32_t a, uint32_t b) {
    uint32_t r; udivmod32(a, b, &r); return r;
}

__attribute__((used)) int32_t __divsi3(int32_t a, int32_t b) {
    uint32_t q = udivmod32(uabs32(a), uabs32(b), 0);
    return ((a < 0) != (b < 0)) ? (int32_t)((uint32_t)0 - q) : (int32_t)q;
}

// C truncates toward zero, so the remainder takes the dividend's sign.
__attribute__((used)) int32_t __modsi3(int32_t a, int32_t b) {
    uint32_t r; udivmod32(uabs32(a), uabs32(b), &r);
    return a < 0 ? (int32_t)((uint32_t)0 - r) : (int32_t)r;
}
