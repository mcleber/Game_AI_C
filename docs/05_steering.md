# Lesson 05 — Steering behaviors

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

Implement the classic steering behaviors described by Craig W. Reynolds (GDC 1999): seek, flee, arrive, pursue, evade and wander.

## Concepts

The FSM of lesson 04 teleports the guard a fixed step toward its goal. Real characters have inertia: they accelerate, turn in curves and brake. Steering produces that with one simple rule:

```text
desired_velocity = direction_to_goal * max_speed
steering_force   = desired_velocity - current_velocity
```

The force is the difference between where the agent wants to go and where it is going now. It is limited to `max_force`, so the agent turns gradually instead of instantly.

Each frame, `gai_agent_integrate` applies the force with **Euler integration** (the simplest way to advance a physics simulation by one time step):

```text
velocity += force * dt     (then limited to max_speed)
position += velocity * dt
```

The six behaviors:

| Behavior | Desired velocity |
|---|---|
| seek | full speed toward the target (overshoots and circles around it) |
| flee | full speed away from the target |
| arrive | like seek, but the speed falls linearly inside `slowing_radius`, reaching zero on the target |
| pursue | seek the point where a moving target **will be**: `target + target_velocity * t`, with `t = distance / max_speed` |
| evade | flee from that predicted point |
| wander | seek a point on a circle placed in front of the agent; the point moves randomly a little each frame, so the path is smooth and organic |

## Step 1: The header

Create `core/include/gameai/steering.h`:

```c
/*
 * steering.h - Steering behaviors.
 *
 * Concept from Craig W. Reynolds, "Steering Behaviors For Autonomous
 * Characters", Game Developers Conference, 1999.
 *
 * Each behavior returns a "steering force": the change of velocity the
 * agent wants this frame. gai_agent_integrate() then applies the force,
 * limited by max_force, and moves the agent, limited by max_speed.
 */
#ifndef GAMEAI_STEERING_H
#define GAMEAI_STEERING_H

#include "gameai/rng.h"
#include "gameai/vec2.h"

typedef struct {
    gai_vec2 position;     /* pixels                                  */
    gai_vec2 velocity;     /* pixels per second                       */
    float    max_speed;    /* largest allowed |velocity|              */
    float    max_force;    /* largest allowed |steering| per second   */
    float    wander_angle; /* internal state of the wander behavior   */
} gai_agent;

void gai_agent_init(gai_agent *agent, gai_vec2 position,
                    float max_speed, float max_force);

/* Moves straight at full speed toward the target. */
gai_vec2 gai_steer_seek(const gai_agent *agent, gai_vec2 target);

/* Moves straight away from the target at full speed. */
gai_vec2 gai_steer_flee(const gai_agent *agent, gai_vec2 target);

/* Like seek, but slows down inside slowing_radius and stops on the target. */
gai_vec2 gai_steer_arrive(const gai_agent *agent, gai_vec2 target,
                          float slowing_radius);

/* Seeks the point where a moving target is predicted to be. */
gai_vec2 gai_steer_pursue(const gai_agent *agent, gai_vec2 target_position,
                          gai_vec2 target_velocity);

/* Flees from the point where a moving target is predicted to be. */
gai_vec2 gai_steer_evade(const gai_agent *agent, gai_vec2 target_position,
                         gai_vec2 target_velocity);

/* Random but smooth walk. Changes agent->wander_angle. */
gai_vec2 gai_steer_wander(gai_agent *agent, gai_rng *rng,
                          float circle_distance, float circle_radius,
                          float angle_change);

/* Applies a steering force for dt seconds and updates the position. */
void gai_agent_integrate(gai_agent *agent, gai_vec2 steering, float dt);

#endif /* GAMEAI_STEERING_H */
```

## Step 2: The implementation

Create `core/src/steering.c`:

```c
/*
 * steering.c - Steering behaviors implementation.
 */
#include <math.h>

#include "gameai/steering.h"

void gai_agent_init(gai_agent *agent, gai_vec2 position,
                    float max_speed, float max_force)
{
    agent->position = position;
    agent->velocity = gai_vec2_make(0.0f, 0.0f);
    agent->max_speed = max_speed;
    agent->max_force = max_force;
    agent->wander_angle = 0.0f;
}

/* steering = desired_velocity - current_velocity */
gai_vec2 gai_steer_seek(const gai_agent *agent, gai_vec2 target)
{
    gai_vec2 to_target = gai_vec2_sub(target, agent->position);
    gai_vec2 desired = gai_vec2_scale(gai_vec2_normalize(to_target),
                                      agent->max_speed);
    return gai_vec2_sub(desired, agent->velocity);
}

gai_vec2 gai_steer_flee(const gai_agent *agent, gai_vec2 target)
{
    gai_vec2 from_target = gai_vec2_sub(agent->position, target);
    gai_vec2 desired = gai_vec2_scale(gai_vec2_normalize(from_target),
                                      agent->max_speed);
    return gai_vec2_sub(desired, agent->velocity);
}

gai_vec2 gai_steer_arrive(const gai_agent *agent, gai_vec2 target,
                          float slowing_radius)
{
    gai_vec2 to_target = gai_vec2_sub(target, agent->position);
    float distance = gai_vec2_length(to_target);
    float speed = agent->max_speed;

    if (distance < 0.5f) {
        /* Close enough: ask for zero velocity, which means "brake". */
        return gai_vec2_scale(agent->velocity, -1.0f);
    }
    if (distance < slowing_radius) {
        /* The speed falls linearly from max_speed to 0 inside the radius. */
        speed = agent->max_speed * (distance / slowing_radius);
    }
    gai_vec2 desired = gai_vec2_scale(gai_vec2_normalize(to_target), speed);
    return gai_vec2_sub(desired, agent->velocity);
}

/* How many seconds ahead to predict: the time the agent would need to
 * reach the target at full speed. */
static float prediction_time(const gai_agent *agent, gai_vec2 target_position)
{
    float distance = gai_vec2_distance(agent->position, target_position);
    if (agent->max_speed <= 0.0f) {
        return 0.0f;
    }
    return distance / agent->max_speed;
}

gai_vec2 gai_steer_pursue(const gai_agent *agent, gai_vec2 target_position,
                          gai_vec2 target_velocity)
{
    float t = prediction_time(agent, target_position);
    gai_vec2 future = gai_vec2_add(target_position,
                                   gai_vec2_scale(target_velocity, t));
    return gai_steer_seek(agent, future);
}

gai_vec2 gai_steer_evade(const gai_agent *agent, gai_vec2 target_position,
                         gai_vec2 target_velocity)
{
    float t = prediction_time(agent, target_position);
    gai_vec2 future = gai_vec2_add(target_position,
                                   gai_vec2_scale(target_velocity, t));
    return gai_steer_flee(agent, future);
}

/* A circle is placed in front of the agent. A point on that circle,
 * given by wander_angle, is the target. The angle moves a little at
 * random every call, so the path is smooth instead of jittery. */
gai_vec2 gai_steer_wander(gai_agent *agent, gai_rng *rng,
                          float circle_distance, float circle_radius,
                          float angle_change)
{
    gai_vec2 heading = gai_vec2_normalize(agent->velocity);
    if (gai_vec2_length(heading) == 0.0f) {
        heading = gai_vec2_make(1.0f, 0.0f); /* standing still: face +x */
    }
    gai_vec2 circle_center = gai_vec2_add(agent->position,
                                          gai_vec2_scale(heading, circle_distance));

    agent->wander_angle += gai_rng_range(rng, -angle_change, angle_change);
    gai_vec2 offset = gai_vec2_make(cosf(agent->wander_angle) * circle_radius,
                                    sinf(agent->wander_angle) * circle_radius);

    return gai_steer_seek(agent, gai_vec2_add(circle_center, offset));
}

/* Euler integration: velocity += force * dt; position += velocity * dt. */
void gai_agent_integrate(gai_agent *agent, gai_vec2 steering, float dt)
{
    gai_vec2 force = gai_vec2_truncate(steering, agent->max_force);
    agent->velocity = gai_vec2_add(agent->velocity, gai_vec2_scale(force, dt));
    agent->velocity = gai_vec2_truncate(agent->velocity, agent->max_speed);
    agent->position = gai_vec2_add(agent->position,
                                   gai_vec2_scale(agent->velocity, dt));
}
```

Points to notice:

- In `gai_steer_arrive`, below 0.5 pixel the desired velocity is zero, so the force is `-velocity`: pure braking.
- `prediction_time` is shared by pursue and evade. Its estimate (time to cover the current distance at full speed) is simple but works well.
- In `gai_steer_wander`, the circle center is `circle_distance` pixels ahead of the agent; `cosf` and `sinf` turn the angle into a point on the circle of radius `circle_radius`.

## Step 3: The test

Create `tests/test_steering.c`:

```c
/*
 * test_steering.c - Tests for the steering behaviors.
 */
#include "gameai/steering.h"
#include "test.h"

/* Runs a behavior for a number of 1/60 s frames. */
#define DT (1.0f / 60.0f)

int main(void)
{
    gai_agent agent;
    gai_vec2 target = gai_vec2_make(300.0f, 0.0f);

    /* Seek: the first force points at the target. */
    gai_agent_init(&agent, gai_vec2_make(0.0f, 0.0f), 100.0f, 400.0f);
    gai_vec2 force = gai_steer_seek(&agent, target);
    CHECK(force.x > 0.0f);
    CHECK_NEAR(force.y, 0.0, 1e-6);

    /* Speed never exceeds max_speed. */
    int speed_ok = 1;
    for (int i = 0; i < 120; i++) {
        gai_agent_integrate(&agent, gai_steer_seek(&agent, target), DT);
        if (gai_vec2_length(agent.velocity) > agent.max_speed + 1e-3f) {
            speed_ok = 0;
        }
    }
    CHECK(speed_ok);
    CHECK(agent.position.x > 100.0f);

    /* Flee: moves away from the target. */
    gai_agent_init(&agent, gai_vec2_make(0.0f, 0.0f), 100.0f, 400.0f);
    for (int i = 0; i < 60; i++) {
        gai_agent_integrate(&agent, gai_steer_flee(&agent, target), DT);
    }
    CHECK(agent.position.x < -10.0f);

    /* Arrive: ends close to the target and almost stopped. */
    gai_agent_init(&agent, gai_vec2_make(0.0f, 0.0f), 100.0f, 400.0f);
    for (int i = 0; i < 60 * 10; i++) {
        gai_agent_integrate(&agent, gai_steer_arrive(&agent, target, 80.0f), DT);
    }
    CHECK(gai_vec2_distance(agent.position, target) < 2.0f);
    CHECK(gai_vec2_length(agent.velocity) < 5.0f);

    /* Pursue: catches a target moving at half speed. */
    gai_vec2 prey = gai_vec2_make(200.0f, 0.0f);
    gai_vec2 prey_velocity = gai_vec2_make(0.0f, 50.0f);
    gai_agent_init(&agent, gai_vec2_make(0.0f, 0.0f), 100.0f, 400.0f);
    float closest = 1e9f;
    for (int i = 0; i < 60 * 10; i++) {
        prey = gai_vec2_add(prey, gai_vec2_scale(prey_velocity, DT));
        gai_agent_integrate(&agent, gai_steer_pursue(&agent, prey, prey_velocity), DT);
        float d = gai_vec2_distance(agent.position, prey);
        if (d < closest) {
            closest = d;
        }
    }
    CHECK(closest < 5.0f);

    /* Wander: same seed gives the same path, and the agent moves. */
    gai_rng r1, r2;
    gai_agent a1, a2;
    gai_rng_seed(&r1, 7u);
    gai_rng_seed(&r2, 7u);
    gai_agent_init(&a1, gai_vec2_make(0.0f, 0.0f), 80.0f, 200.0f);
    gai_agent_init(&a2, gai_vec2_make(0.0f, 0.0f), 80.0f, 200.0f);
    for (int i = 0; i < 300; i++) {
        gai_agent_integrate(&a1, gai_steer_wander(&a1, &r1, 40.0f, 20.0f, 0.5f), DT);
        gai_agent_integrate(&a2, gai_steer_wander(&a2, &r2, 40.0f, 20.0f, 0.5f), DT);
    }
    CHECK(a1.position.x == a2.position.x && a1.position.y == a2.position.y);
    CHECK(gai_vec2_length(a1.position) > 10.0f);

    TEST_REPORT("steering");
}
```

Each check simulates many frames of 1/60 s, as a game at 60 frames per second would.

## Step 4: The demo

Create `demos/demo_steering.c`:

```c
/*
 * demo_steering.c - Draws steering paths as text.
 *
 * Three agents start at the left side of a 60 x 20 character field:
 *   S - seek a target at the right (overshoots and circles around it);
 *   A - arrive at the same target (slows down and stops);
 *   W - wander (random smooth walk).
 * The target is drawn as X. Each agent leaves its letter where it passes.
 */
#include <stdio.h>
#include <string.h>

#include "gameai/steering.h"

#define COLS 60
#define ROWS 20
#define SCALE 10.0f /* world pixels per character */

static void plot(char field[ROWS][COLS + 1], gai_vec2 p, char c)
{
    int col = (int)(p.x / SCALE);
    int row = (int)(p.y / SCALE);
    if (col >= 0 && col < COLS && row >= 0 && row < ROWS && field[row][col] == ' ') {
        field[row][col] = c;
    }
}

int main(void)
{
    char field[ROWS][COLS + 1];
    for (int r = 0; r < ROWS; r++) {
        memset(field[r], ' ', COLS);
        field[r][COLS] = '\0';
    }

    gai_vec2 target = gai_vec2_make(450.0f, 100.0f);
    gai_agent seek, arrive, wander;
    gai_agent_init(&seek, gai_vec2_make(20.0f, 30.0f), 120.0f, 150.0f);
    gai_agent_init(&arrive, gai_vec2_make(20.0f, 170.0f), 120.0f, 150.0f);
    gai_agent_init(&wander, gai_vec2_make(20.0f, 100.0f), 60.0f, 100.0f);
    gai_rng rng;
    gai_rng_seed(&rng, 2026u);

    const float dt = 1.0f / 30.0f;
    for (int frame = 0; frame < 30 * 8; frame++) {
        gai_agent_integrate(&seek, gai_steer_seek(&seek, target), dt);
        gai_agent_integrate(&arrive, gai_steer_arrive(&arrive, target, 120.0f), dt);
        gai_agent_integrate(&wander, gai_steer_wander(&wander, &rng, 30.0f, 15.0f, 0.4f), dt);
        if (frame % 3 == 0) {
            plot(field, seek.position, 'S');
            plot(field, arrive.position, 'A');
            plot(field, wander.position, 'W');
        }
    }
    int tc = (int)(target.x / SCALE);
    int tr = (int)(target.y / SCALE);
    field[tr][tc] = 'X';

    printf("+");
    for (int c = 0; c < COLS; c++) putchar('-');
    printf("+\n");
    for (int r = 0; r < ROWS; r++) {
        printf("|%s|\n", field[r]);
    }
    printf("+");
    for (int c = 0; c < COLS; c++) putchar('-');
    printf("+\n");
    printf("arrive: distance to target %.2f, speed %.2f\n",
           gai_vec2_distance(arrive.position, target), gai_vec2_length(arrive.velocity));
    return 0;
}
```

The world (600 × 200 pixels) is drawn as 60 × 20 characters: each character covers 10 × 10 pixels.

## Step 5: Build and run

```bash
make test
./build/demos/demo_steering
```

Expected test result:

```text
fsm              9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text
+------------------------------------------------------------+
|                                                            |
|                                                            |
|                                                            |
|  SSSSSS                                                    |
|        SSSSSSS                                             |
|               SSSSSS                                       |
|                     SSSSS                                  |
|                           SSSSS                            |
|                                SS SSSS                     |
|  WWW                                  SS SSSAAAA           |
|    WWWWW                              AAAAAAXSSSS          |
|         WWW                    AA AAAA                     |
|           WWW             AAAAA                            |
|             WWW     AAAAA                                  |
|               AAAAAA                                       |
|        AAAAAAA   WWW                                       |
|  AAAAAA            WWW                                     |
|                      WWW              WW                   |
|                         WWWWW     WWWWW                    |
|                             WWWWWWW                        |
+------------------------------------------------------------+
arrive: distance to target 5.10, speed 14.40
```

How to read the drawing: the field is the world seen from above, 8 seconds of simulation. `X` is the target. Each letter marks a place where an agent passed (one mark every 3 frames, so letters close together mean slow movement and gaps mean fast movement). `S` (seek) starts at the top-left, reaches the target at full speed, passes it and turns back. `A` (arrive) starts at the bottom-left and its marks get closer together as it brakes near `X`. `W` (wander) walks a smooth random curve. The last line gives the distance between the arrive agent and the target, and its speed, both after the 8 seconds: it is still braking.

## Summary

Steering turns "go there" into natural movement. Lesson 12 exposes these behaviors as a Godot node. The next lesson computes **where** to go when walls are in the way: path finding with A*.
