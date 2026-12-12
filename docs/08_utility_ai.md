# Lesson 08 — Utility AI

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The header](#step-1-the-header)
- [Step 2: The implementation](#step-2-the-implementation)
- [Step 3: The test](#step-3-the-test)
- [Step 4: The demo](#step-4-the-demo)
- [Step 5: Build and run](#step-5-build-and-run)
- [Summary](#summary)

## Goal

Choose actions by giving each one a score of usefulness, in the style described by Dave Mark ("Behavioral Mathematics for Game AI", 2009).

## Concepts

FSMs and behavior trees use yes/no rules ("battery below 30 %?"). Utility AI uses **degrees**: a little hungry, very tired, some danger. Every frame each action receives a score, and the highest score wins.

**Inputs** are facts of the world scaled to `0..1` (0 = none, 1 = maximum): hunger, health, distance to the enemy divided by the sight range, and so on.

**Response curves** turn an input into a `0..1` value with the desired shape:

| Curve | Formula | Shape |
|---|---|---|
| linear | `m * (x - c) + b` | straight line; with `m = -1, b = 1` it becomes `1 - x` (inverted) |
| polynomial | `m * |x - c|^k + b` | with `k = 2`: grows slowly, then fast (the need becomes urgent late) |
| logistic | `1 / (1 + e^(-m * (x - c)))` | S-shaped step centered at `c`; `m` sets how sharp the step is |

Results are clamped (forced) into `0..1`.

A **consideration** is one input passed through one curve. An **action** has one or more considerations, and its score is their **product**. A product means every consideration must agree: a single 0 (for example "danger is high" for the action "sleep") vetoes the action.

**Compensation.** Multiplying many numbers below 1 always gives a smaller number, so actions with more considerations would lose unfairly. Dave Mark's compensation factor gives part of the loss back:

```text
modification = 1 - 1/n          (n = number of considerations)
makeup       = (1 - score) * modification
score        = score + makeup * score
```

Finally the score is multiplied by the action's `weight`, which lets the designer favor or disfavor an action as a whole.

## Step 1: The header

Create `core/include/gameai/utility.h`:

```c
/*
 * utility.h - Utility AI.
 *
 * Every possible action gets a score between 0 and 1 that says how
 * useful it is right now. The agent picks the action with the highest
 * score.
 *
 * A score is built from "considerations". A consideration reads one input
 * of the world (already scaled to the range 0..1, such as "health" or
 * "distance to enemy") and passes it through a response curve that turns
 * the input into a 0..1 value. The scores of all considerations of an
 * action are multiplied, so any consideration at 0 vetoes the action.
 *
 * Reference: Dave Mark, "Behavioral Mathematics for Game AI",
 * Course Technology, 2009.
 */
#ifndef GAMEAI_UTILITY_H
#define GAMEAI_UTILITY_H

#define GAI_UTILITY_MAX_CONSIDERATIONS 8

typedef enum {
    GAI_CURVE_LINEAR,     /* y = m * (x - c) + b           */
    GAI_CURVE_POLYNOMIAL, /* y = m * (x - c)^k + b         */
    GAI_CURVE_LOGISTIC    /* y = 1 / (1 + e^(-m * (x - c))) */
} gai_curve_type;

typedef struct {
    gai_curve_type type;
    float m; /* slope or steepness          */
    float k; /* exponent (POLYNOMIAL only)  */
    float b; /* vertical shift              */
    float c; /* horizontal shift            */
} gai_curve;

typedef struct {
    const char *name;
    int         input; /* index in the inputs array */
    gai_curve   curve;
} gai_consideration;

typedef struct {
    const char       *name;
    float             weight; /* multiplies the final score; 1.0 = neutral */
    gai_consideration considerations[GAI_UTILITY_MAX_CONSIDERATIONS];
    int               consideration_count;
} gai_utility_action;

/* Evaluates a curve and clamps the result to [0, 1]. */
float gai_curve_eval(const gai_curve *curve, float x);

/* Score of one action for the given inputs. */
float gai_utility_score(const gai_utility_action *action, const float *inputs);

/* Returns the index of the best action. If scores is not NULL it receives
 * the score of every action. Returns -1 if action_count is 0. */
int gai_utility_choose(const gai_utility_action *actions, int action_count,
                       const float *inputs, float *scores);

#endif /* GAMEAI_UTILITY_H */
```

## Step 2: The implementation

Create `core/src/utility.c`:

```c
/*
 * utility.c - Utility AI implementation.
 */
#include <math.h>
#include <stddef.h>

#include "gameai/utility.h"

static float clamp01(float v)
{
    if (v < 0.0f) {
        return 0.0f;
    }
    if (v > 1.0f) {
        return 1.0f;
    }
    return v;
}

float gai_curve_eval(const gai_curve *curve, float x)
{
    float y = 0.0f;
    x = clamp01(x);
    switch (curve->type) {
    case GAI_CURVE_LINEAR:
        y = curve->m * (x - curve->c) + curve->b;
        break;
    case GAI_CURVE_POLYNOMIAL:
        y = curve->m * powf(fabsf(x - curve->c), curve->k) + curve->b;
        break;
    case GAI_CURVE_LOGISTIC:
        y = 1.0f / (1.0f + expf(-curve->m * (x - curve->c)));
        break;
    }
    return clamp01(y);
}

float gai_utility_score(const gai_utility_action *action, const float *inputs)
{
    int n = action->consideration_count;
    if (n == 0) {
        return 0.0f;
    }

    float score = 1.0f;
    for (int i = 0; i < n; i++) {
        const gai_consideration *c = &action->considerations[i];
        score *= gai_curve_eval(&c->curve, inputs[c->input]);
        if (score <= 0.0f) {
            return 0.0f; /* vetoed: no need to look further */
        }
    }

    /* Compensation: multiplying many values below 1 shrinks the score, so
     * an action with many considerations would always lose. This step
     * (also from Dave Mark's work) gives part of the loss back. */
    float modification = 1.0f - 1.0f / (float)n;
    float makeup = (1.0f - score) * modification;
    score = score + makeup * score;

    return score * action->weight;
}

int gai_utility_choose(const gai_utility_action *actions, int action_count,
                       const float *inputs, float *scores)
{
    int best = -1;
    float best_score = -1.0f;
    for (int i = 0; i < action_count; i++) {
        float s = gai_utility_score(&actions[i], inputs);
        if (scores != NULL) {
            scores[i] = s;
        }
        if (s > best_score) {
            best_score = s;
            best = i;
        }
    }
    return best;
}
```

`powf(fabsf(x - c), k)` uses the absolute value because raising a negative number to a fractional power is undefined for real numbers.

## Step 3: The test

Create `tests/test_utility.c`:

```c
/*
 * test_utility.c - Tests for utility AI.
 */
#include "gameai/utility.h"
#include "test.h"

enum { IN_HEALTH, IN_ENEMY_NEAR, IN_COUNT };

int main(void)
{
    /* Curves. */
    gai_curve linear = { GAI_CURVE_LINEAR, 1.0f, 0.0f, 0.0f, 0.0f };
    gai_curve inverse = { GAI_CURVE_LINEAR, -1.0f, 0.0f, 1.0f, 0.0f };
    gai_curve square = { GAI_CURVE_POLYNOMIAL, 1.0f, 2.0f, 0.0f, 0.0f };
    gai_curve logistic = { GAI_CURVE_LOGISTIC, 10.0f, 0.0f, 0.0f, 0.5f };
    CHECK_NEAR(gai_curve_eval(&linear, 0.3f), 0.3, 1e-6);
    CHECK_NEAR(gai_curve_eval(&inverse, 0.3f), 0.7, 1e-6);
    CHECK_NEAR(gai_curve_eval(&square, 0.5f), 0.25, 1e-6);
    CHECK_NEAR(gai_curve_eval(&logistic, 0.5f), 0.5, 1e-6);
    CHECK(gai_curve_eval(&logistic, 0.9f) > 0.95f);
    CHECK_NEAR(gai_curve_eval(&linear, 2.0f), 1.0, 1e-6); /* input clamped */

    /* Two actions: heal when health is low, attack when the enemy is near
     * and health is high. */
    gai_utility_action actions[2] = {
        { "heal", 1.0f, { { "low health", IN_HEALTH, inverse } }, 1 },
        { "attack", 1.0f,
          { { "enemy near", IN_ENEMY_NEAR, linear },
            { "healthy", IN_HEALTH, linear } },
          2 },
    };
    float scores[2];

    float hurt[IN_COUNT] = { 0.1f, 0.9f };
    CHECK(gai_utility_choose(actions, 2, hurt, scores) == 0);

    float strong[IN_COUNT] = { 0.9f, 0.9f };
    CHECK(gai_utility_choose(actions, 2, strong, scores) == 1);
    CHECK(scores[1] > scores[0]);

    /* A consideration at zero vetoes the action. */
    float no_enemy[IN_COUNT] = { 1.0f, 0.0f };
    CHECK_NEAR(gai_utility_score(&actions[1], no_enemy), 0.0, 1e-6);

    /* Compensation: two considerations of 0.8 score more than 0.64. */
    float both[IN_COUNT] = { 0.8f, 0.8f };
    CHECK(gai_utility_score(&actions[1], both) > 0.64f);

    CHECK(gai_utility_choose(actions, 0, hurt, NULL) == -1);
    TEST_REPORT("utility");
}
```

## Step 4: The demo

Create `demos/demo_utility.c`:

```c
/*
 * demo_utility.c - A creature that chooses actions with utility AI.
 *
 * Inputs (all scaled to 0..1): hunger, tiredness, danger.
 * Actions: eat, sleep, flee, explore.
 * Each simulated hour the creature picks the best action, and the action
 * changes the inputs.
 */
#include <stdio.h>

#include "gameai/utility.h"

enum { HUNGER, TIREDNESS, DANGER, INPUT_COUNT };
enum { EAT, SLEEP, FLEE, EXPLORE, ACTION_COUNT };

static float clamp01(float v)
{
    return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
}

int main(void)
{
    /* Curve shorthands: { type, m, k, b, c } */
    const gai_curve rising = { GAI_CURVE_POLYNOMIAL, 1.0f, 2.0f, 0.0f, 0.0f };  /* x^2   */
    const gai_curve urgent = { GAI_CURVE_LOGISTIC, 12.0f, 0.0f, 0.0f, 0.6f };   /* step near 0.6 */
    const gai_curve calm   = { GAI_CURVE_LINEAR, -1.0f, 0.0f, 1.0f, 0.0f };     /* 1 - x */
    const gai_curve fresh  = { GAI_CURVE_LINEAR, -0.8f, 0.0f, 1.0f, 0.0f };     /* 1 - 0.8x */

    const gai_utility_action actions[ACTION_COUNT] = {
        [EAT]     = { "eat", 1.0f, { { "hungry", HUNGER, rising }, { "safe", DANGER, calm } }, 2 },
        [SLEEP]   = { "sleep", 1.0f, { { "tired", TIREDNESS, rising }, { "safe", DANGER, calm } }, 2 },
        [FLEE]    = { "flee", 1.0f, { { "danger", DANGER, urgent } }, 1 },
        [EXPLORE] = { "explore", 0.5f, { { "rested", TIREDNESS, fresh }, { "fed", HUNGER, fresh } }, 2 },
    };

    float in[INPUT_COUNT] = { 0.2f, 0.1f, 0.0f };
    float scores[ACTION_COUNT];

    printf("hour hunger tired danger | eat   sleep flee  explore | choice\n");
    for (int hour = 0; hour < 24; hour++) {
        /* A predator shows up between hours 10 and 12. */
        in[DANGER] = (hour >= 10 && hour <= 12) ? 0.9f : 0.05f;

        int choice = gai_utility_choose(actions, ACTION_COUNT, in, scores);
        printf("%4d  %.2f  %.2f  %.2f  | %.2f  %.2f  %.2f  %.2f    | %s\n", hour,
               in[HUNGER], in[TIREDNESS], in[DANGER],
               scores[EAT], scores[SLEEP], scores[FLEE], scores[EXPLORE],
               actions[choice].name);

        /* Effects of the chosen action, plus time passing. */
        switch (choice) {
        case EAT:     in[HUNGER] -= 0.6f; break;
        case SLEEP:   in[TIREDNESS] -= 0.5f; break;
        case FLEE:    in[TIREDNESS] += 0.15f; break;
        case EXPLORE: in[HUNGER] += 0.1f; in[TIREDNESS] += 0.1f; break;
        }
        in[HUNGER] = clamp01(in[HUNGER] + 0.08f);
        in[TIREDNESS] = clamp01(in[TIREDNESS] + 0.05f);
    }
    return 0;
}
```

## Step 5: Build and run

```bash
make test
./build/demos/demo_utility
```

Expected test result:

```text
astar            17 checks, 0 failed
bt               17 checks, 0 failed
fsm              9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
utility          12 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text
hour hunger tired danger | eat   sleep flee  explore | choice
   0  0.20  0.10  0.05  | 0.06  0.01  0.00  0.43    | explore
   1  0.38  0.25  0.05  | 0.20  0.09  0.00  0.34    | explore
   2  0.56  0.40  0.05  | 0.40  0.22  0.00  0.25    | eat
   3  0.04  0.45  0.05  | 0.00  0.27  0.00  0.37    | explore
   4  0.22  0.60  0.05  | 0.07  0.45  0.00  0.28    | sleep
   5  0.30  0.15  0.05  | 0.12  0.03  0.00  0.39    | explore
   6  0.48  0.30  0.05  | 0.30  0.12  0.00  0.30    | eat
   7  0.00  0.35  0.05  | 0.00  0.17  0.00  0.41    | explore
   8  0.18  0.50  0.05  | 0.05  0.33  0.00  0.32    | sleep
   9  0.26  0.05  0.05  | 0.09  0.00  0.00  0.43    | explore
  10  0.44  0.20  0.90  | 0.03  0.01  0.97  0.33    | flee
  11  0.52  0.40  0.90  | 0.04  0.02  0.97  0.26    | flee
  12  0.60  0.60  0.90  | 0.05  0.05  0.97  0.18    | flee
  13  0.68  0.80  0.05  | 0.56  0.73  0.00  0.12    | sleep
  14  0.76  0.35  0.05  | 0.67  0.17  0.00  0.19    | eat
  15  0.24  0.40  0.05  | 0.08  0.22  0.00  0.34    | explore
  16  0.42  0.55  0.05  | 0.24  0.39  0.00  0.24    | sleep
  17  0.50  0.10  0.05  | 0.33  0.01  0.00  0.34    | explore
  18  0.68  0.25  0.05  | 0.56  0.09  0.00  0.24    | eat
  19  0.16  0.30  0.05  | 0.04  0.12  0.00  0.39    | explore
  20  0.34  0.45  0.05  | 0.16  0.27  0.00  0.30    | explore
  21  0.52  0.60  0.05  | 0.35  0.45  0.00  0.20    | sleep
  22  0.60  0.15  0.05  | 0.45  0.03  0.00  0.29    | eat
  23  0.08  0.20  0.05  | 0.01  0.06  0.00  0.44    | explore
```

How to read the output: one line per simulated hour. The first three columns are the inputs at the start of the hour (0 = none, 1 = maximum). The next four columns are the scores of the actions `eat`, `sleep`, `flee` and `explore`, and `choice` is the action with the highest score. Example, hour 13: hunger 0.68 and tiredness 0.80 give `eat` 0.56 and `sleep` 0.73, so the creature sleeps. Between hours 10 and 12 danger is 0.90; the logistic curve of `flee` is then near 1 (0.97) and the "safe" consideration (`1 - danger` = 0.10) pushes `eat` and `sleep` close to 0, so the creature flees.

## Summary

Utility AI produces smooth, context-aware choices from simple curves. Designers tune the curves instead of rewriting rules. The next lesson starts machine learning: a neural network written from scratch.
