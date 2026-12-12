# Lesson 02 — 2D vectors

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The header](#step-1-the-header)
- [Step 2: The implementation](#step-2-the-implementation)
- [Step 3: The test](#step-3-the-test)
- [Step 4: Build and run](#step-4-build-and-run)
- [Summary](#summary)

## Goal

Write `gai_vec2`, the 2D vector type used by steering, guards and the Godot nodes.

## Concepts

A 2D vector is a pair of numbers `(x, y)`. The same type represents three different things in game AI:

- a **position**: where an object is, in pixels;
- a **velocity**: how many pixels per second it moves along x and along y;
- a **force** (here: a "steering force"): how much the velocity should change.

Operations used by the course:

| Operation | Formula | Typical use |
|---|---|---|
| add | `(a.x + b.x, a.y + b.y)` | position + velocity × time |
| subtract | `(a.x - b.x, a.y - b.y)` | `target - position` = arrow from the agent to the target |
| scale | `(v.x * s, v.y * s)` | change the length, keep the direction |
| dot product | `a.x * b.x + a.y * b.y` | building block of the length; also measures how aligned two vectors are |
| length | `sqrt(x² + y²)` | speed, distance |
| normalize | `v / length(v)` | direction only (length 1), called a unit vector |
| truncate | shorten to `max` if longer | speed limits, force limits |

Godot's y axis points **down**: `(0, 0)` is the top-left corner of the screen. The math does not change, only the picture.

## Step 1: The header

Create `core/include/gameai/vec2.h`:

```c
/*
 * vec2.h - 2D vector math used by every other module.
 *
 * A vector is a pair (x, y). It can mean a position (where something is),
 * a velocity (how fast and in which direction it moves) or a force
 * (how much it wants to change its velocity).
 */
#ifndef GAMEAI_VEC2_H
#define GAMEAI_VEC2_H

typedef struct {
    float x;
    float y;
} gai_vec2;

gai_vec2 gai_vec2_make(float x, float y);
gai_vec2 gai_vec2_add(gai_vec2 a, gai_vec2 b);
gai_vec2 gai_vec2_sub(gai_vec2 a, gai_vec2 b);
gai_vec2 gai_vec2_scale(gai_vec2 v, float s);
float    gai_vec2_dot(gai_vec2 a, gai_vec2 b);
float    gai_vec2_length(gai_vec2 v);
float    gai_vec2_distance(gai_vec2 a, gai_vec2 b);
gai_vec2 gai_vec2_normalize(gai_vec2 v);
gai_vec2 gai_vec2_truncate(gai_vec2 v, float max_length);

#endif /* GAMEAI_VEC2_H */
```

`#ifndef GAMEAI_VEC2_H` / `#define` / `#endif` is an include guard: if two files include the header, its content is compiled only once.

The functions take and return vectors **by value** (a copy). A `gai_vec2` is only 8 bytes, so copying is as cheap as passing a pointer, and the code reads like math: `gai_vec2_add(a, b)`.

## Step 2: The implementation

Create `core/src/vec2.c`:

```c
/*
 * vec2.c - Implementation of the 2D vector functions.
 */
#include <math.h>

#include "gameai/vec2.h"

gai_vec2 gai_vec2_make(float x, float y)
{
    gai_vec2 v = { x, y };
    return v;
}

gai_vec2 gai_vec2_add(gai_vec2 a, gai_vec2 b)
{
    return gai_vec2_make(a.x + b.x, a.y + b.y);
}

gai_vec2 gai_vec2_sub(gai_vec2 a, gai_vec2 b)
{
    return gai_vec2_make(a.x - b.x, a.y - b.y);
}

gai_vec2 gai_vec2_scale(gai_vec2 v, float s)
{
    return gai_vec2_make(v.x * s, v.y * s);
}

float gai_vec2_dot(gai_vec2 a, gai_vec2 b)
{
    return a.x * b.x + a.y * b.y;
}

float gai_vec2_length(gai_vec2 v)
{
    return sqrtf(gai_vec2_dot(v, v));
}

float gai_vec2_distance(gai_vec2 a, gai_vec2 b)
{
    return gai_vec2_length(gai_vec2_sub(a, b));
}

/* Returns a vector with the same direction and length 1.
 * A zero vector has no direction, so it is returned unchanged. */
gai_vec2 gai_vec2_normalize(gai_vec2 v)
{
    float len = gai_vec2_length(v);
    if (len <= 0.0f) {
        return v;
    }
    return gai_vec2_scale(v, 1.0f / len);
}

/* Limits the length of a vector without changing its direction. */
gai_vec2 gai_vec2_truncate(gai_vec2 v, float max_length)
{
    float len = gai_vec2_length(v);
    if (len > max_length && len > 0.0f) {
        return gai_vec2_scale(v, max_length / len);
    }
    return v;
}
```

Points to notice:

- `gai_vec2 v = { x, y };` initializes the struct fields in order.
- `sqrtf` is the `float` version of `sqrt` (from `math.h`). Using the `f` versions avoids silent conversions to `double`.
- `gai_vec2_normalize` checks for length 0: dividing by zero would produce NaN ("not a number"), a special float value that spreads into every calculation it touches.
- `gai_vec2_truncate` keeps the direction and changes only the length, by scaling with `max_length / len`.

## Step 3: The test

Create `tests/test_vec2.c`:

```c
/*
 * test_vec2.c - Tests for the 2D vector functions.
 */
#include "gameai/vec2.h"
#include "test.h"

int main(void)
{
    gai_vec2 a = gai_vec2_make(3.0f, 4.0f);
    gai_vec2 b = gai_vec2_make(1.0f, 2.0f);

    gai_vec2 sum = gai_vec2_add(a, b);
    CHECK_NEAR(sum.x, 4.0, 1e-6);
    CHECK_NEAR(sum.y, 6.0, 1e-6);

    gai_vec2 diff = gai_vec2_sub(a, b);
    CHECK_NEAR(diff.x, 2.0, 1e-6);
    CHECK_NEAR(diff.y, 2.0, 1e-6);

    CHECK_NEAR(gai_vec2_length(a), 5.0, 1e-6);
    CHECK_NEAR(gai_vec2_dot(a, b), 11.0, 1e-6);
    CHECK_NEAR(gai_vec2_distance(a, b), 2.8284271, 1e-5);

    gai_vec2 unit = gai_vec2_normalize(a);
    CHECK_NEAR(gai_vec2_length(unit), 1.0, 1e-6);
    CHECK_NEAR(unit.x, 0.6, 1e-6);

    gai_vec2 zero = gai_vec2_normalize(gai_vec2_make(0.0f, 0.0f));
    CHECK(zero.x == 0.0f && zero.y == 0.0f);

    gai_vec2 short_v = gai_vec2_truncate(a, 2.5f);
    CHECK_NEAR(gai_vec2_length(short_v), 2.5, 1e-6);
    gai_vec2 same = gai_vec2_truncate(a, 10.0f);
    CHECK_NEAR(same.x, 3.0, 1e-6);

    TEST_REPORT("vec2");
}
```

The vector `(3, 4)` is used because its length is exactly 5 (a 3-4-5 right triangle), which makes the expected values easy to verify by hand.

## Step 4: Build and run

```bash
make test
```

Expected result (the compiler lines are omitted):

```text
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

## Summary

`gai_vec2` and its nine functions are ready. The next lesson adds a random number generator, needed by wandering agents and by evolution.
