# Lesson 10 — Neuroevolution: learning Pong by evolution

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The header](#step-1-the-header)
- [Step 2: The implementation](#step-2-the-implementation)
- [Step 3: The test](#step-3-the-test)
- [Step 4: The Pong demo](#step-4-the-pong-demo)
- [Step 5: Build and run](#step-5-build-and-run)
- [Summary](#summary)

## Goal

Write a genetic algorithm (J. H. Holland, 1975) and use it to evolve the neural network of lesson 09 into a Pong player, without ever telling it the correct move.

## Concepts

**Neuroevolution** trains neural networks with evolution instead of backpropagation. It only needs a **fitness**: one number that says how well a network did at the whole task (here: how many times it hit the ball).

The genetic algorithm in five steps:

1. **Population**: create many random **genomes**. A genome is a network's flat parameter array (lesson 09); each value is a **gene**.
2. **Evaluation**: play the game with every genome and record its fitness.
3. **Elitism**: copy the best genomes unchanged into the next generation, so the best solution is never lost.
4. **Selection + crossover**: to make each other child, pick two parents by **tournament** (draw a few random genomes and keep the best one) and take each gene from one parent or the other at random (**uniform crossover**).
5. **Mutation**: add small normal-distributed noise (lesson 03) to a few genes, which creates variety the parents did not have.

Repeat from step 2. Each loop is a **generation**.

The fitness also gives partial credit: a network that misses the ball by a little scores more than one that misses by a lot. Without that, all first-generation networks would score 0 and selection would have nothing to work with.

**Generalization.** A network could learn the exact games it was tested on and fail on others. The demo evaluates every genome on 6 games, and at the end tests the champion on 6 games it never saw (a different random seed).

## Step 1: The header

Create `core/include/gameai/evolve.h`:

```c
/*
 * evolve.h - Neuroevolution with a simple genetic algorithm.
 *
 * Instead of computing gradients, a population of candidate solutions
 * ("genomes", here: the flat parameter arrays of neural networks) is
 * tested on the task. Each genome gets a "fitness" score: higher is
 * better. The next generation is built from the best ones:
 *   elitism    - the best genomes are copied unchanged;
 *   selection  - parents are picked by tournament (the best of a few
 *                random genomes);
 *   crossover  - a child takes each gene from one of its two parents;
 *   mutation   - some genes get small random noise added.
 *
 * Reference: J. H. Holland, "Adaptation in Natural and Artificial
 * Systems", University of Michigan Press, 1975.
 */
#ifndef GAMEAI_EVOLVE_H
#define GAMEAI_EVOLVE_H

#include "gameai/rng.h"

#define GAI_EVO_MAX_ELITES 16

/* Returns the fitness of one genome. context is passed through unchanged. */
typedef float (*gai_fitness_fn)(const float *genome, int genome_length, void *context);

typedef struct {
    int     population_size;
    int     genome_length;
    float  *genomes;         /* population_size * genome_length values */
    float  *fitness;         /* one value per genome                    */
    float  *next;            /* buffer for building the next generation */
    int     elite_count;     /* default 2, at most GAI_EVO_MAX_ELITES   */
    int     tournament_size; /* default 3                               */
    float   mutation_rate;   /* chance per gene, default 0.1            */
    float   mutation_std;    /* noise size, default 0.3                 */
    int     generation;
    gai_rng rng;
} gai_evolution;

/* Creates a random population (genes drawn from [-1, 1]).
 * Returns 0 on success, -1 on error. */
int  gai_evo_init(gai_evolution *evo, int population_size, int genome_length,
                  uint32_t seed);
void gai_evo_free(gai_evolution *evo);

/* Computes the fitness of every genome. */
void gai_evo_evaluate(gai_evolution *evo, gai_fitness_fn fitness, void *context);

/* Replaces the population with a new generation. Call after evaluate. */
void gai_evo_next_generation(gai_evolution *evo);

/* Index of the genome with the highest fitness. */
int gai_evo_best(const gai_evolution *evo);

const float *gai_evo_genome(const gai_evolution *evo, int index);

#endif /* GAMEAI_EVOLVE_H */
```

`gai_fitness_fn` is a function pointer: the algorithm does not know the task. It only calls the function the game provides.

## Step 2: The implementation

Create `core/src/evolve.c`:

```c
/*
 * evolve.c - Genetic algorithm implementation.
 */
#include <stdlib.h>
#include <string.h>

#include "gameai/evolve.h"

int gai_evo_init(gai_evolution *evo, int population_size, int genome_length,
                 uint32_t seed)
{
    size_t total = (size_t)population_size * (size_t)genome_length;

    evo->genomes = NULL;
    evo->fitness = NULL;
    evo->next = NULL;
    if (population_size < 2 || genome_length < 1) {
        return -1;
    }
    evo->population_size = population_size;
    evo->genome_length = genome_length;
    evo->elite_count = 2;
    evo->tournament_size = 3;
    evo->mutation_rate = 0.1f;
    evo->mutation_std = 0.3f;
    evo->generation = 0;
    gai_rng_seed(&evo->rng, seed);

    evo->genomes = malloc(sizeof(float) * total);
    evo->next = malloc(sizeof(float) * total);
    evo->fitness = calloc((size_t)population_size, sizeof(float));
    if (evo->genomes == NULL || evo->next == NULL || evo->fitness == NULL) {
        gai_evo_free(evo);
        return -1;
    }
    for (size_t i = 0; i < total; i++) {
        evo->genomes[i] = gai_rng_range(&evo->rng, -1.0f, 1.0f);
    }
    return 0;
}

void gai_evo_free(gai_evolution *evo)
{
    free(evo->genomes);
    free(evo->next);
    free(evo->fitness);
    evo->genomes = NULL;
    evo->next = NULL;
    evo->fitness = NULL;
}

const float *gai_evo_genome(const gai_evolution *evo, int index)
{
    return evo->genomes + (size_t)index * (size_t)evo->genome_length;
}

void gai_evo_evaluate(gai_evolution *evo, gai_fitness_fn fitness, void *context)
{
    for (int i = 0; i < evo->population_size; i++) {
        evo->fitness[i] = fitness(gai_evo_genome(evo, i), evo->genome_length, context);
    }
}

int gai_evo_best(const gai_evolution *evo)
{
    int best = 0;
    for (int i = 1; i < evo->population_size; i++) {
        if (evo->fitness[i] > evo->fitness[best]) {
            best = i;
        }
    }
    return best;
}

/* Picks tournament_size random genomes and returns the best of them. */
static int tournament(gai_evolution *evo)
{
    int best = gai_rng_int(&evo->rng, evo->population_size);
    for (int i = 1; i < evo->tournament_size; i++) {
        int other = gai_rng_int(&evo->rng, evo->population_size);
        if (evo->fitness[other] > evo->fitness[best]) {
            best = other;
        }
    }
    return best;
}

static int is_chosen(const int *chosen, int count, int index)
{
    for (int i = 0; i < count; i++) {
        if (chosen[i] == index) {
            return 1;
        }
    }
    return 0;
}

void gai_evo_next_generation(gai_evolution *evo)
{
    int len = evo->genome_length;
    int elites = evo->elite_count;
    if (elites > evo->population_size) {
        elites = evo->population_size;
    }
    if (elites > GAI_EVO_MAX_ELITES) {
        elites = GAI_EVO_MAX_ELITES;
    }

    /* 1. Elitism: copy the best genomes, best first. A simple repeated
     *    search is enough for small populations. */
    int chosen[GAI_EVO_MAX_ELITES];
    for (int e = 0; e < elites; e++) {
        int best = -1;
        for (int i = 0; i < evo->population_size; i++) {
            if (is_chosen(chosen, e, i)) {
                continue;
            }
            if (best < 0 || evo->fitness[i] > evo->fitness[best]) {
                best = i;
            }
        }
        chosen[e] = best;
        memcpy(evo->next + (size_t)e * len, gai_evo_genome(evo, best),
               sizeof(float) * (size_t)len);
    }

    /* 2. The rest: selection, crossover and mutation. */
    for (int c = elites; c < evo->population_size; c++) {
        const float *mom = gai_evo_genome(evo, tournament(evo));
        const float *dad = gai_evo_genome(evo, tournament(evo));
        float *child = evo->next + (size_t)c * len;
        for (int g = 0; g < len; g++) {
            child[g] = (gai_rng_float(&evo->rng) < 0.5f) ? mom[g] : dad[g];
            if (gai_rng_float(&evo->rng) < evo->mutation_rate) {
                child[g] += gai_rng_gauss(&evo->rng) * evo->mutation_std;
            }
        }
    }

    /* 3. Swap buffers: the new generation becomes the population. */
    float *tmp = evo->genomes;
    evo->genomes = evo->next;
    evo->next = tmp;
    evo->generation++;
}
```

Points to notice:

- Two buffers (`genomes` and `next`) are used: the new generation is built in `next` while the old one is still being read, and then the two pointers are swapped. Nothing is copied back.
- `(size_t)` conversions keep index calculations in the type used for memory sizes, which avoids overflow on large populations.

## Step 3: The test

Create `tests/test_evolve.c`:

```c
/*
 * test_evolve.c - Tests for the genetic algorithm.
 *
 * Task: find a genome equal to a hidden target vector. Fitness is the
 * negative squared distance to the target, so 0 is perfect.
 */
#include "gameai/evolve.h"
#include "test.h"

#define LENGTH 8

static float fitness(const float *genome, int length, void *context)
{
    const float *target = context;
    float error = 0.0f;
    for (int i = 0; i < length; i++) {
        float d = genome[i] - target[i];
        error += d * d;
    }
    return -error;
}

int main(void)
{
    float target[LENGTH] = { 0.5f, -0.25f, 0.9f, 0.0f, -0.7f, 0.3f, 0.1f, -0.9f };
    gai_evolution evo;
    CHECK(gai_evo_init(&evo, 40, LENGTH, 123u) == 0);

    gai_evo_evaluate(&evo, fitness, target);
    float first_best = evo.fitness[gai_evo_best(&evo)];

    float previous_best = first_best;
    int never_worse = 1;
    for (int g = 0; g < 150; g++) {
        gai_evo_next_generation(&evo);
        gai_evo_evaluate(&evo, fitness, target);
        float best = evo.fitness[gai_evo_best(&evo)];
        if (best < previous_best - 1e-6f) {
            never_worse = 0; /* elitism keeps the best, so it cannot drop */
        }
        previous_best = best;
    }
    CHECK(never_worse);
    CHECK(previous_best > first_best);
    CHECK(previous_best > -0.01f);
    CHECK(evo.generation == 150);

    gai_evolution bad;
    CHECK(gai_evo_init(&bad, 1, LENGTH, 1u) == -1);

    gai_evo_free(&evo);
    TEST_REPORT("evolve");
}
```

The task is artificial (find a hidden vector) but its perfect fitness is known (0), so the test can check that evolution converges and that the best fitness never gets worse between generations (thanks to elitism).

## Step 4: The Pong demo

Create `demos/demo_pong_evolve.c`:

```c
/*
 * demo_pong_evolve.c - A neural network learns to play Pong by evolution.
 *
 * The court is the square 0..1 x 0..1. The AI paddle moves up and down on
 * the left edge; the other three sides are walls that bounce the ball.
 * Each frame the network sees the ball and the paddle and outputs the
 * paddle velocity. Nobody tells the network what the right move is:
 * the genetic algorithm only keeps the networks that hit the ball more.
 */
#include <stdio.h>
#include <string.h>

#include "gameai/evolve.h"
#include "gameai/nn.h"

#define DT            (1.0f / 60.0f)
#define PADDLE_HALF   0.08f   /* half of the paddle height          */
#define PADDLE_SPEED  1.2f    /* court units per second             */
#define BALL_SPEED    0.9f
#define MAX_HITS      20      /* an episode stops after this many   */
#define EPISODES      6       /* each genome plays this many games  */

typedef struct {
    float ball_x, ball_y, ball_vx, ball_vy;
    float paddle_y;
    int   hits;
} pong;

static void pong_reset(pong *p, gai_rng *rng)
{
    p->ball_x = 0.7f;
    p->ball_y = gai_rng_range(rng, 0.2f, 0.8f);
    p->ball_vx = -BALL_SPEED * 0.8f;
    p->ball_vy = gai_rng_range(rng, -0.6f, 0.6f) * BALL_SPEED;
    p->paddle_y = 0.5f;
    p->hits = 0;
}

/* Advances one frame. Returns 0 while the game goes on, or the distance
 * between ball and paddle (> 0) when the ball is missed. */
static float pong_step(pong *p, float paddle_command)
{
    p->paddle_y += paddle_command * PADDLE_SPEED * DT;
    if (p->paddle_y < PADDLE_HALF) p->paddle_y = PADDLE_HALF;
    if (p->paddle_y > 1.0f - PADDLE_HALF) p->paddle_y = 1.0f - PADDLE_HALF;

    p->ball_x += p->ball_vx * DT;
    p->ball_y += p->ball_vy * DT;
    if (p->ball_y < 0.0f) { p->ball_y = -p->ball_y; p->ball_vy = -p->ball_vy; }
    if (p->ball_y > 1.0f) { p->ball_y = 2.0f - p->ball_y; p->ball_vy = -p->ball_vy; }
    if (p->ball_x > 1.0f) { p->ball_x = 2.0f - p->ball_x; p->ball_vx = -p->ball_vx; }

    if (p->ball_x <= 0.0f) {
        float offset = p->ball_y - p->paddle_y;
        if (offset >= -PADDLE_HALF && offset <= PADDLE_HALF) {
            p->ball_x = -p->ball_x;
            p->ball_vx = -p->ball_vx;
            /* Hitting with the edge of the paddle sends the ball at an angle. */
            p->ball_vy += offset / PADDLE_HALF * 0.4f;
            p->hits++;
        } else {
            float miss = offset < 0.0f ? -offset : offset;
            return miss;
        }
    }
    return 0.0f;
}

/* Network inputs, all roughly in -1..1. */
static void observe(const pong *p, float *in)
{
    in[0] = p->ball_x * 2.0f - 1.0f;
    in[1] = (p->ball_y - p->paddle_y) * 2.0f;
    in[2] = p->ball_vx / BALL_SPEED;
    in[3] = p->ball_vy / BALL_SPEED;
    in[4] = p->paddle_y * 2.0f - 1.0f;
}

typedef struct {
    gai_nn  *nn;
    uint32_t seed;
} trial;

/* Plays EPISODES games. Fitness = hits + a bonus for missing by little,
 * so that even the first, bad networks can be ranked. */
static float play(const float *genome, int length, void *context)
{
    trial *t = context;
    gai_rng rng;
    float fitness = 0.0f;
    float in[5];

    memcpy(t->nn->params, genome, sizeof(float) * (size_t)length);
    gai_rng_seed(&rng, t->seed);
    for (int e = 0; e < EPISODES; e++) {
        pong p;
        pong_reset(&p, &rng);
        for (;;) {
            observe(&p, in);
            float command = gai_nn_forward(t->nn, in)[0];
            float miss = pong_step(&p, command);
            if (miss > 0.0f) {
                fitness += p.hits + (1.0f - miss);
                break;
            }
            if (p.hits >= MAX_HITS) {
                fitness += p.hits + 1.0f;
                break;
            }
        }
    }
    return fitness;
}

int main(void)
{
    const int sizes[3] = { 5, 6, 1 };
    gai_rng rng;
    gai_rng_seed(&rng, 11u);
    gai_nn nn;
    if (gai_nn_init(&nn, sizes, 3, &rng) != 0) {
        return 1;
    }

    gai_evolution evo;
    if (gai_evo_init(&evo, 60, nn.param_count, 2026u) != 0) {
        return 1;
    }
    trial t = { &nn, 99u };
    const float perfect = EPISODES * (MAX_HITS + 1.0f);

    printf("network 5-6-1, %d parameters, population %d\n", nn.param_count, evo.population_size);
    printf("generation  best fitness  (perfect = %.0f)\n", perfect);
    for (int g = 0; g <= 60; g++) {
        gai_evo_evaluate(&evo, play, &t);
        float best = evo.fitness[gai_evo_best(&evo)];
        if (g % 5 == 0) {
            printf("%10d  %12.2f\n", g, best);
        }
        if (g < 60) {
            gai_evo_next_generation(&evo);
        }
    }

    /* Test the champion on games it never saw (different seed). */
    trial fresh = { &nn, 12345u };
    float score = play(gai_evo_genome(&evo, gai_evo_best(&evo)), nn.param_count, &fresh);
    printf("champion on %d new games: fitness %.2f of %.0f\n", EPISODES, score, perfect);

    gai_evo_free(&evo);
    gai_nn_free(&nn);
    return 0;
}
```

The network has 5 inputs (ball x, ball y relative to the paddle, ball velocity x and y, paddle y, all scaled to about `-1..1`), 6 hidden neurons and 1 output: the paddle command, where -1 is full speed up and +1 full speed down. `memcpy` loads each genome into the network's `params` array before it plays: this is where the flat layout of lesson 09 pays off.

## Step 5: Build and run

```bash
make test
./build/demos/demo_pong_evolve
```

Expected test result (all modules of the core are now done):

```text
astar            17 checks, 0 failed
bt               17 checks, 0 failed
evolve           6 checks, 0 failed
fsm              9 checks, 0 failed
nn               9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
utility          12 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text
network 5-6-1, 43 parameters, population 60
generation  best fitness  (perfect = 126)
         0          7.93
         5         24.08
        10         39.21
        15         91.47
        20        126.00
        25        126.00
        30        126.00
        35        126.00
        40        126.00
        45        126.00
        50        126.00
        55        126.00
        60        126.00
champion on 6 new games: fitness 126.00 of 126
```

How to read the output: `best fitness` is the fitness of the best genome of that generation. One game gives at most 21 points (20 hits, the limit of a game, plus 1), so 6 games give at most 126. Generation 0 (random networks) scores 7.93; the best genome reaches 126.00, the maximum, by generation 20 (only every 5th generation is printed). The last line plays the champion on 6 new games and it again scores 126.00 of 126, so it learned to play rather than memorizing the 6 training games.

## Summary

The core library is complete: vectors, random numbers, FSM, steering, A*, behavior trees, utility AI, a neural network and neuroevolution, all in plain C and tested. The next two lessons connect it to Godot.
