# Lesson 04 — Finite State Machines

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

Write a reusable finite state machine (FSM) and use it for a guard that patrols, chases and returns to its post.

## Concepts

An FSM is the most used AI technique in games. The character is always in **exactly one state**, and each state decides when to move to another one:

```text
            sees player                 player far away
  PATROL ---------------->  CHASE  ---------------------->  RETURN
    ^                         ^                               |
    |                         +------- sees player ----------+|
    +---------------------------- back at post ---------------+
```

Each state has three moments:

- **enter**: runs once when the state starts (play a sound, pick a target);
- **update**: runs every frame and returns the next state;
- **exit**: runs once when the state ends.

The module keeps states in a table (an array of structs with function pointers). A **function pointer** is a variable that holds the address of a function, so the same FSM code can run any behavior. Example: `gai_fsm_update_fn` is "a function that receives `void *context, float dt` and returns `int`".

`void *context` is a pointer without a type: the FSM passes it to the callbacks without looking at it. The game puts its own data there (the guard struct), and each callback converts it back to the right type.

`dt` ("delta time") is the time since the last frame, in seconds. Moving `speed * dt` pixels per frame makes the speed independent of the frame rate.

## Step 1: The header

Create `core/include/gameai/fsm.h`:

```c
/*
 * fsm.h - Finite State Machine (FSM).
 *
 * An FSM keeps an agent in exactly one state at a time (for example
 * PATROL, CHASE or RETURN). Each state has three optional callbacks:
 *   on_enter  - runs once when the state starts;
 *   on_update - runs every frame and returns the id of the next state
 *               (returning its own id means "stay here");
 *   on_exit   - runs once when the state ends.
 *
 * The machine does not know what the states mean. The game passes a
 * "context" pointer (any data, such as the agent struct) that is handed
 * to every callback.
 */
#ifndef GAMEAI_FSM_H
#define GAMEAI_FSM_H

typedef void (*gai_fsm_enter_fn)(void *context);
typedef int  (*gai_fsm_update_fn)(void *context, float dt);
typedef void (*gai_fsm_exit_fn)(void *context);

typedef struct {
    const char       *name;      /* for logs and debugging */
    gai_fsm_enter_fn  on_enter;  /* may be NULL */
    gai_fsm_update_fn on_update; /* may be NULL (stays in the state) */
    gai_fsm_exit_fn   on_exit;   /* may be NULL */
} gai_fsm_state;

typedef struct {
    const gai_fsm_state *states;        /* array owned by the caller */
    int                  state_count;
    int                  current;       /* id = index in the states array */
    float                time_in_state; /* seconds since the last change */
    void                *context;
} gai_fsm;

/* Prepares the machine and enters the initial state. */
void gai_fsm_init(gai_fsm *fsm, const gai_fsm_state *states, int state_count,
                  int initial_state, void *context);

/* Runs one frame. Returns 1 if the state changed, 0 otherwise. */
int gai_fsm_update(gai_fsm *fsm, float dt);

/* Forces a change of state (runs on_exit and on_enter). */
void gai_fsm_change(gai_fsm *fsm, int new_state);

const char *gai_fsm_current_name(const gai_fsm *fsm);

#endif /* GAMEAI_FSM_H */
```

## Step 2: The implementation

Create `core/src/fsm.c`:

```c
/*
 * fsm.c - Finite State Machine implementation.
 */
#include <stddef.h>

#include "gameai/fsm.h"

static int is_valid(const gai_fsm *fsm, int state)
{
    return state >= 0 && state < fsm->state_count;
}

void gai_fsm_init(gai_fsm *fsm, const gai_fsm_state *states, int state_count,
                  int initial_state, void *context)
{
    fsm->states = states;
    fsm->state_count = state_count;
    fsm->current = is_valid(fsm, initial_state) ? initial_state : 0;
    fsm->time_in_state = 0.0f;
    fsm->context = context;

    if (fsm->states[fsm->current].on_enter != NULL) {
        fsm->states[fsm->current].on_enter(fsm->context);
    }
}

void gai_fsm_change(gai_fsm *fsm, int new_state)
{
    if (!is_valid(fsm, new_state)) {
        return;
    }
    if (fsm->states[fsm->current].on_exit != NULL) {
        fsm->states[fsm->current].on_exit(fsm->context);
    }
    fsm->current = new_state;
    fsm->time_in_state = 0.0f;
    if (fsm->states[fsm->current].on_enter != NULL) {
        fsm->states[fsm->current].on_enter(fsm->context);
    }
}

int gai_fsm_update(gai_fsm *fsm, float dt)
{
    const gai_fsm_state *state = &fsm->states[fsm->current];
    int next = fsm->current;

    fsm->time_in_state += dt;
    if (state->on_update != NULL) {
        next = state->on_update(fsm->context, dt);
    }
    if (next != fsm->current && is_valid(fsm, next)) {
        gai_fsm_change(fsm, next);
        return 1;
    }
    return 0;
}

const char *gai_fsm_current_name(const gai_fsm *fsm)
{
    return fsm->states[fsm->current].name;
}
```

Points to notice:

- `is_valid` is `static`: it is visible only inside `fsm.c`. Helper functions that are not part of the public interface are always `static`.
- Every callback may be `NULL`; the code checks before calling.
- `gai_fsm_update` returns 1 when the state changed. Callers can use it to log or animate the change.

## Step 3: The test

Create `tests/test_fsm.c`:

```c
/*
 * test_fsm.c - Tests for the finite state machine.
 */
#include "gameai/fsm.h"
#include "test.h"

enum { IDLE, WORK, COUNT };

typedef struct {
    int   enter_work;
    int   exit_idle;
    float energy;
} worker;

static int idle_update(void *context, float dt)
{
    worker *w = context;
    w->energy += dt;
    return (w->energy >= 1.0f) ? WORK : IDLE;
}

static void idle_exit(void *context)
{
    ((worker *)context)->exit_idle++;
}

static void work_enter(void *context)
{
    ((worker *)context)->enter_work++;
}

static int work_update(void *context, float dt)
{
    worker *w = context;
    w->energy -= dt;
    return (w->energy <= 0.0f) ? IDLE : WORK;
}

static const gai_fsm_state states[COUNT] = {
    [IDLE] = { "IDLE", NULL, idle_update, idle_exit },
    [WORK] = { "WORK", work_enter, work_update, NULL },
};

int main(void)
{
    worker w = { 0, 0, 0.0f };
    gai_fsm fsm;
    gai_fsm_init(&fsm, states, COUNT, IDLE, &w);
    CHECK(fsm.current == IDLE);

    /* Four steps of 0.25 s fill the energy and switch to WORK. */
    int changed = 0;
    for (int i = 0; i < 4; i++) {
        changed += gai_fsm_update(&fsm, 0.25f);
    }
    CHECK(changed == 1);
    CHECK(fsm.current == WORK);
    CHECK(w.enter_work == 1);
    CHECK(w.exit_idle == 1);
    CHECK(fsm.time_in_state == 0.0f);

    /* Working drains the energy and goes back to IDLE. */
    for (int i = 0; i < 4; i++) {
        gai_fsm_update(&fsm, 0.25f);
    }
    CHECK(fsm.current == IDLE);

    /* Invalid states are ignored. */
    gai_fsm_change(&fsm, 99);
    CHECK(fsm.current == IDLE);
    CHECK(gai_fsm_current_name(&fsm)[0] == 'I');

    TEST_REPORT("fsm");
}
```

`[IDLE] = { ... }` is a **designated initializer**: it fills element `IDLE` of the array, so the order of the table always matches the enum, even if the enum changes.

## Step 4: The demo

Create `demos/demo_fsm.c`:

```c
/*
 * demo_fsm.c - A guard controlled by a finite state machine.
 *
 * The guard walks between two points (PATROL). When the player comes
 * within sight range it runs after the player (CHASE). When the player
 * escapes it walks back to its post (RETURN), then patrols again.
 * The player moves along a fixed script so the run is always the same.
 */
#include <stdio.h>

#include "gameai/fsm.h"
#include "gameai/vec2.h"

enum { PATROL, CHASE, RETURN, STATE_COUNT };

typedef struct {
    gai_vec2 position;
    gai_vec2 patrol_a;
    gai_vec2 patrol_b;
    gai_vec2 *player;
    int      going_to_b;
    float    speed;
    float    sight;
} guard;

/* Moves the guard toward a point. Returns 1 when it arrives. */
static int move_toward(guard *g, gai_vec2 point, float speed, float dt)
{
    gai_vec2 to_point = gai_vec2_sub(point, g->position);
    float distance = gai_vec2_length(to_point);
    float step = speed * dt;
    if (distance <= step) {
        g->position = point;
        return 1;
    }
    g->position = gai_vec2_add(g->position,
                               gai_vec2_scale(gai_vec2_normalize(to_point), step));
    return 0;
}

static int sees_player(const guard *g)
{
    return gai_vec2_distance(g->position, *g->player) < g->sight;
}

static int patrol_update(void *context, float dt)
{
    guard *g = context;
    gai_vec2 goal = g->going_to_b ? g->patrol_b : g->patrol_a;
    if (move_toward(g, goal, g->speed, dt)) {
        g->going_to_b = !g->going_to_b;
    }
    return sees_player(g) ? CHASE : PATROL;
}

static int chase_update(void *context, float dt)
{
    guard *g = context;
    move_toward(g, *g->player, g->speed * 1.5f, dt);
    /* Gives up when the player is twice the sight range away. */
    return (gai_vec2_distance(g->position, *g->player) > 2.0f * g->sight) ? RETURN : CHASE;
}

static int return_update(void *context, float dt)
{
    guard *g = context;
    if (sees_player(g)) {
        return CHASE;
    }
    return move_toward(g, g->patrol_a, g->speed, dt) ? PATROL : RETURN;
}

static void enter_log(const char *name)
{
    printf("    -> entering %s\n", name);
}
static void patrol_enter(void *context) { (void)context; enter_log("PATROL"); }
static void chase_enter(void *context)  { (void)context; enter_log("CHASE"); }
static void return_enter(void *context) { (void)context; enter_log("RETURN"); }

static const gai_fsm_state states[STATE_COUNT] = {
    [PATROL] = { "PATROL", patrol_enter, patrol_update, NULL },
    [CHASE]  = { "CHASE",  chase_enter,  chase_update,  NULL },
    [RETURN] = { "RETURN", return_enter, return_update, NULL },
};

int main(void)
{
    gai_vec2 player = gai_vec2_make(400.0f, 300.0f);
    guard g = {
        .position = gai_vec2_make(100.0f, 100.0f),
        .patrol_a = gai_vec2_make(100.0f, 100.0f),
        .patrol_b = gai_vec2_make(300.0f, 100.0f),
        .player = &player,
        .going_to_b = 1,
        .speed = 60.0f,
        .sight = 120.0f,
    };
    gai_fsm fsm;
    const float dt = 0.1f;

    printf("time  state   guard(x,y)      player(x,y)\n");
    gai_fsm_init(&fsm, states, STATE_COUNT, PATROL, &g);

    for (int frame = 0; frame <= 300; frame++) {
        float t = frame * dt;
        /* Player script: walks close to the guard's route, then runs away. */
        if (t < 8.0f) {
            player = gai_vec2_add(player, gai_vec2_make(-20.0f * dt, -20.0f * dt));
        } else {
            player = gai_vec2_add(player, gai_vec2_make(130.0f * dt, 0.0f));
        }
        gai_fsm_update(&fsm, dt);
        if (frame % 20 == 0) {
            printf("%4.1f  %-6s  (%6.1f,%6.1f)  (%6.1f,%6.1f)\n", t,
                   gai_fsm_current_name(&fsm), g.position.x, g.position.y,
                   player.x, player.y);
        }
    }
    return 0;
}
```

The player follows a fixed script so that the output is the same on every run: it walks toward the patrol route for 8 seconds, then runs away to the right.

## Step 5: Build and run

```bash
make test
./build/demos/demo_fsm
```

Expected test result:

```text
fsm              9 checks, 0 failed
rng              5 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text
time  state   guard(x,y)      player(x,y)
    -> entering PATROL
 0.0  PATROL  ( 106.0, 100.0)  ( 398.0, 298.0)
 2.0  PATROL  ( 226.0, 100.0)  ( 358.0, 258.0)
 4.0  PATROL  ( 258.0, 100.0)  ( 318.0, 218.0)
 6.0  PATROL  ( 138.0, 100.0)  ( 278.0, 178.0)
    -> entering CHASE
 8.0  CHASE   ( 192.0, 120.4)  ( 253.0, 140.0)
10.0  CHASE   ( 370.8, 136.5)  ( 513.0, 140.0)
12.0  CHASE   ( 550.8, 138.7)  ( 773.0, 140.0)
    -> entering RETURN
14.0  RETURN  ( 506.1, 131.9)  (1033.0, 140.0)
16.0  RETURN  ( 386.5, 122.5)  (1293.0, 140.0)
18.0  RETURN  ( 266.8, 113.1)  (1553.0, 140.0)
20.0  RETURN  ( 147.2, 103.7)  (1813.0, 140.0)
    -> entering PATROL
22.0  PATROL  ( 172.0, 100.0)  (2073.0, 140.0)
24.0  PATROL  ( 292.0, 100.0)  (2333.0, 140.0)
26.0  PATROL  ( 192.0, 100.0)  (2593.0, 140.0)
28.0  PATROL  ( 124.0, 100.0)  (2853.0, 140.0)
30.0  PATROL  ( 244.0, 100.0)  (3113.0, 140.0)
```

How to read the demo output: each line is one moment of the simulation. `time` is the simulated time in seconds; `state` is the current FSM state; `guard(x,y)` and `player(x,y)` are positions in pixels. Lines starting with `->` are printed by the `on_enter` callbacks when a state starts. The guard patrols between x = 100 and x = 300; between 6.0 s and 8.0 s the player comes closer than 120 pixels (the sight range) and the guard switches to CHASE; when the player gets more than 240 pixels away it switches to RETURN, walks back to (100, 100), and patrols again.

## Summary

The FSM is generic: the states are data (a table) and the behavior lives in small functions. Lesson 12 uses this same module inside a Godot node. The next lesson makes movement smooth with steering behaviors.
