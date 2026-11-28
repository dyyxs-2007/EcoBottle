#include "eco_internal.h"

/* Portable PCG32 (O'Neill 2014), bit-identical across macOS/iOS/Python/Linux. */

void eco_rng_seed(eco_rng_t* rng, uint64_t initstate, uint64_t initseq) {
    rng->state = 0u;
    rng->inc = (initseq << 1u) | 1u;
    (void)eco_rng_u32(rng);
    rng->state += initstate;
    (void)eco_rng_u32(rng);
}

uint32_t eco_rng_u32(eco_rng_t* rng) {
    uint64_t oldstate = rng->state;
    rng->state = oldstate * 6364136223846793005ULL + rng->inc;
    uint32_t xorshifted = (uint32_t)(((oldstate >> 18u) ^ oldstate) >> 27u);
    uint32_t rot = (uint32_t)(oldstate >> 59u);
    return (xorshifted >> rot) | (xorshifted << ((-rot) & 31u));
}

double eco_rng_uniform01(eco_rng_t* rng) {
    /* 53-bit precision double in [0, 1) */
    uint64_t a = (uint64_t)eco_rng_u32(rng) >> 5u;
    uint64_t b = (uint64_t)eco_rng_u32(rng) >> 6u;
    return (double)((a << 26u) | b) * (1.0 / 9007199254740992.0);
}
