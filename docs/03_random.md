# Lesson 03 — Repeatable random numbers

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The header](#step-1-the-header)
- [Step 2: The implementation](#step-2-the-implementation)
- [Step 3: The test](#step-3-the-test)
- [Step 4: Build and run](#step-4-build-and-run)
- [Summary](#summary)

## Goal

Write `gai_rng`, a small random number generator that gives the same sequence on every machine for the same seed.

## Concepts

Computers generate **pseudo-random** numbers: a formula turns the current number (the "state") into the next one. The first state is the **seed**. Same seed, same sequence.

The C library's `rand()` is not used because its formula changes between systems and its quality is poor on some of them. Results of tests and of evolution runs (lesson 10) must be repeatable, so the course uses its own generator.

**xorshift32** (George Marsaglia, 2003) updates a 32-bit state with three shifts and three XORs. XOR (`^`, "exclusive or") flips the bits of one number where the other number has a 1. It is fast, tiny and good enough for games. Its only trap: a state of 0 stays 0 forever, so the seed function replaces 0 by another value.

Other distributions are built from the raw 32-bit numbers:

- `gai_rng_float`: uniform in `[0, 1)` (every value equally likely; 1 itself excluded).
- `gai_rng_range`: uniform in `[lo, hi)`.
- `gai_rng_int`: whole number in `[0, n)`.
- `gai_rng_gauss`: normal distribution (the "bell curve"), with mean 0 and standard deviation 1 (about 68 % of the values fall between -1 and 1). Small values are common and large ones rare, which is what mutation in lesson 10 needs. It uses the Box-Muller transform (G. E. P. Box and M. E. Muller, 1958).

## Step 1: The header

Create `core/include/gameai/rng.h`:

```c
/*
 * rng.h - Small deterministic random number generator.
 *
 * "Deterministic" means: the same seed always produces the same sequence.
 * This makes tests and experiments repeatable, which rand() from the C
 * library does not guarantee across systems.
 *
 * Algorithm: xorshift32 (George Marsaglia, "Xorshift RNGs",
 * Journal of Statistical Software, 2003).
 */
#ifndef GAMEAI_RNG_H
#define GAMEAI_RNG_H

#include <stdint.h>

typedef struct {
    uint32_t state;
} gai_rng;

void     gai_rng_seed(gai_rng *rng, uint32_t seed);
uint32_t gai_rng_next(gai_rng *rng);
float    gai_rng_float(gai_rng *rng);                    /* [0, 1)    */
float    gai_rng_range(gai_rng *rng, float lo, float hi); /* [lo, hi) */
int      gai_rng_int(gai_rng *rng, int n);               /* [0, n)    */
float    gai_rng_gauss(gai_rng *rng);                    /* mean 0, std 1 */

#endif /* GAMEAI_RNG_H */
```

`uint32_t` (from `stdint.h`) is an unsigned integer of exactly 32 bits. The exact size matters: the shifts of xorshift32 are designed for 32 bits.

## Step 2: The implementation

Create `core/src/rng.c`:

```c
/*
 * rng.c - xorshift32 random number generator.
 */
#include <math.h>

#include "gameai/rng.h"

void gai_rng_seed(gai_rng *rng, uint32_t seed)
{
    /* xorshift never leaves the state 0, so 0 is not a valid seed. */
    rng->state = (seed != 0u) ? seed : 0x9E3779B9u;
}

uint32_t gai_rng_next(gai_rng *rng)
{
    uint32_t x = rng->state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rng->state = x;
    return x;
}

float gai_rng_float(gai_rng *rng)
{
    /* Keep the top 24 bits: a float holds 24 bits of precision. */
    return (float)(gai_rng_next(rng) >> 8) / 16777216.0f;
}

float gai_rng_range(gai_rng *rng, float lo, float hi)
{
    return lo + (hi - lo) * gai_rng_float(rng);
}

int gai_rng_int(gai_rng *rng, int n)
{
    if (n <= 0) {
        return 0;
    }
    return (int)(gai_rng_next(rng) % (uint32_t)n);
}

/* Box-Muller transform: turns two uniform numbers into one number with a
 * normal (bell-shaped) distribution. */
float gai_rng_gauss(gai_rng *rng)
{
    float u1 = gai_rng_float(rng);
    float u2 = gai_rng_float(rng);
    if (u1 < 1e-7f) {
        u1 = 1e-7f; /* log(0) is undefined */
    }
    return sqrtf(-2.0f * logf(u1)) * cosf(6.28318530718f * u2);
}
```

Points to notice:

- `gai_rng_float` keeps the top 24 bits (`>> 8`) and divides by 2²⁴ = 16777216. A `float` stores 24 bits of precision, so this gives every representable step between 0 and 1 without rounding up to 1.0.
- `% (uint32_t)n` (remainder of the division) maps the number to `[0, n)`.
- In `gai_rng_gauss`, `6.28318530718f` is 2π; `u1` is never allowed to be 0 because `logf(0)` is minus infinity.

## Step 3: The test

Create `tests/test_rng.c`:

```c
/*
 * test_rng.c - Tests for the random number generator.
 */
#include "gameai/rng.h"
#include "test.h"

int main(void)
{
    gai_rng a, b;
    gai_rng_seed(&a, 42u);
    gai_rng_seed(&b, 42u);

    /* Same seed, same sequence. */
    int same = 1;
    for (int i = 0; i < 100; i++) {
        if (gai_rng_next(&a) != gai_rng_next(&b)) {
            same = 0;
        }
    }
    CHECK(same);

    /* Values stay inside their ranges, and the mean of [0,1) is near 0.5. */
    int in_range = 1;
    double mean = 0.0;
    double gauss_mean = 0.0;
    for (int i = 0; i < 10000; i++) {
        float f = gai_rng_float(&a);
        float r = gai_rng_range(&a, -2.0f, 3.0f);
        int k = gai_rng_int(&a, 7);
        if (f < 0.0f || f >= 1.0f || r < -2.0f || r >= 3.0f || k < 0 || k >= 7) {
            in_range = 0;
        }
        mean += f;
        gauss_mean += gai_rng_gauss(&a);
    }
    CHECK(in_range);
    CHECK_NEAR(mean / 10000.0, 0.5, 0.02);
    CHECK_NEAR(gauss_mean / 10000.0, 0.0, 0.05);

    /* Seed 0 is replaced by a valid seed instead of getting stuck at 0. */
    gai_rng z;
    gai_rng_seed(&z, 0u);
    CHECK(gai_rng_next(&z) != 0u);

    TEST_REPORT("rng");
}
```

The test checks repeatability, the ranges, and that the averages are where they should be: 0.5 for uniform `[0, 1)` and 0 for the normal distribution, over 10 000 samples.

## Step 4: Build and run

```bash
make test
```

Expected result:

```text
rng              5 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

## Summary

The library has vectors and repeatable randomness. The next lesson starts the actual AI with finite state machines.
