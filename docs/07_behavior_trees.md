# Lesson 07 — Behavior trees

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

Implement a behavior tree (BT) with sequence, selector, inverter and leaf nodes, and use it for a worker robot that manages its battery.

## Concepts

FSMs get hard to maintain when a character has many states, because every state must know all its exits. A behavior tree organizes decisions as a tree that is evaluated ("ticked") from the root every frame. Each node returns a status:

| Status | Meaning |
|---|---|
| SUCCESS | finished and worked |
| FAILURE | finished and did not work |
| RUNNING | still working, needs more frames |

Node types:

| Node | Rule | Reads as |
|---|---|---|
| Leaf | calls a C function (a **condition** such as "battery low?" or an **action** such as "charge") | — |
| Sequence | ticks children left to right; stops and returns at the first child that is not SUCCESS | "A, then B, then C" (AND) |
| Selector | ticks children left to right; stops and returns at the first child that is not FAILURE | "A, else B, else C" (OR) |
| Inverter | swaps SUCCESS and FAILURE of its only child | NOT |

Priorities come from the order of the children: the first child of a selector is the most important. Adding a behavior means adding a branch, without touching the others.

**Memory of RUNNING.** When a child returns RUNNING, its sequence or selector remembers the child's position (`running_child`) and resumes there on the next tick. Without it, a sequence "walk to charger, then charge" would re-run "walk" every frame.

**No dynamic memory.** All nodes live in a fixed array inside `gai_bt` and refer to their children by index. Nothing is allocated, so there is nothing to free and no risk of memory leaks (memory that is allocated and never released).

## Step 1: The header

Create `core/include/gameai/bt.h`:

```c
/*
 * bt.h - Behavior Tree (BT).
 *
 * A behavior tree is a tree of small decisions. Every frame the tree is
 * "ticked" from the root. Each node answers with a status:
 *   SUCCESS - finished and worked;
 *   FAILURE - finished and did not work;
 *   RUNNING - needs more frames (for example, "walk to the door").
 *
 * Node types in this module:
 *   LEAF     - calls a C function (a condition or an action);
 *   SEQUENCE - runs children left to right, stops at the first one that
 *              does not succeed ("do A, then B, then C");
 *   SELECTOR - runs children left to right, stops at the first one that
 *              does not fail ("try A, else B, else C");
 *   INVERTER - swaps SUCCESS and FAILURE of its single child ("NOT").
 *
 * Sequences and selectors remember a RUNNING child and resume from it on
 * the next tick instead of starting over.
 *
 * All nodes live in a fixed array inside gai_bt, so no memory is
 * allocated. Nodes refer to each other by index.
 */
#ifndef GAMEAI_BT_H
#define GAMEAI_BT_H

#define GAI_BT_MAX_NODES    64
#define GAI_BT_MAX_CHILDREN 8

typedef enum {
    GAI_BT_SUCCESS,
    GAI_BT_FAILURE,
    GAI_BT_RUNNING
} gai_bt_status;

typedef enum {
    GAI_BT_LEAF,
    GAI_BT_SEQUENCE,
    GAI_BT_SELECTOR,
    GAI_BT_INVERTER
} gai_bt_type;

typedef gai_bt_status (*gai_bt_leaf_fn)(void *context);

typedef struct {
    gai_bt_type    type;
    const char    *name;
    gai_bt_leaf_fn fn;                             /* LEAF only        */
    int            children[GAI_BT_MAX_CHILDREN];  /* node indices     */
    int            child_count;
    int            running_child;                  /* resume position  */
} gai_bt_node;

typedef struct {
    gai_bt_node nodes[GAI_BT_MAX_NODES];
    int         node_count;
    int         root;
} gai_bt;

void gai_bt_init(gai_bt *bt);

/* Each add function returns the new node index, or -1 if the tree is full. */
int gai_bt_add_leaf(gai_bt *bt, const char *name, gai_bt_leaf_fn fn);
int gai_bt_add_sequence(gai_bt *bt, const char *name);
int gai_bt_add_selector(gai_bt *bt, const char *name);
int gai_bt_add_inverter(gai_bt *bt, const char *name);

/* Appends child to parent. Returns 0 on success, -1 on error. */
int gai_bt_add_child(gai_bt *bt, int parent, int child);

void gai_bt_set_root(gai_bt *bt, int root);

/* Ticks the whole tree once. */
gai_bt_status gai_bt_tick(gai_bt *bt, void *context);

const char *gai_bt_status_name(gai_bt_status status);

#endif /* GAMEAI_BT_H */
```

## Step 2: The implementation

Create `core/src/bt.c`:

```c
/*
 * bt.c - Behavior Tree implementation.
 */
#include <stddef.h>

#include "gameai/bt.h"

void gai_bt_init(gai_bt *bt)
{
    bt->node_count = 0;
    bt->root = -1;
}

static int add_node(gai_bt *bt, gai_bt_type type, const char *name, gai_bt_leaf_fn fn)
{
    if (bt->node_count >= GAI_BT_MAX_NODES) {
        return -1;
    }
    int index = bt->node_count++;
    gai_bt_node *node = &bt->nodes[index];
    node->type = type;
    node->name = name;
    node->fn = fn;
    node->child_count = 0;
    node->running_child = 0;
    if (bt->root < 0) {
        bt->root = index; /* the first node is the root by default */
    }
    return index;
}

int gai_bt_add_leaf(gai_bt *bt, const char *name, gai_bt_leaf_fn fn)
{
    return add_node(bt, GAI_BT_LEAF, name, fn);
}

int gai_bt_add_sequence(gai_bt *bt, const char *name)
{
    return add_node(bt, GAI_BT_SEQUENCE, name, NULL);
}

int gai_bt_add_selector(gai_bt *bt, const char *name)
{
    return add_node(bt, GAI_BT_SELECTOR, name, NULL);
}

int gai_bt_add_inverter(gai_bt *bt, const char *name)
{
    return add_node(bt, GAI_BT_INVERTER, name, NULL);
}

int gai_bt_add_child(gai_bt *bt, int parent, int child)
{
    if (parent < 0 || parent >= bt->node_count || child < 0 || child >= bt->node_count) {
        return -1;
    }
    gai_bt_node *node = &bt->nodes[parent];
    if (node->type == GAI_BT_LEAF) {
        return -1;
    }
    if (node->type == GAI_BT_INVERTER && node->child_count >= 1) {
        return -1;
    }
    if (node->child_count >= GAI_BT_MAX_CHILDREN) {
        return -1;
    }
    node->children[node->child_count++] = child;
    return 0;
}

void gai_bt_set_root(gai_bt *bt, int root)
{
    bt->root = root;
}

static gai_bt_status tick_node(gai_bt *bt, int index, void *context)
{
    gai_bt_node *node = &bt->nodes[index];

    switch (node->type) {
    case GAI_BT_LEAF:
        return node->fn(context);

    case GAI_BT_SEQUENCE:
        for (int i = node->running_child; i < node->child_count; i++) {
            gai_bt_status status = tick_node(bt, node->children[i], context);
            if (status == GAI_BT_RUNNING) {
                node->running_child = i;
                return GAI_BT_RUNNING;
            }
            if (status == GAI_BT_FAILURE) {
                node->running_child = 0;
                return GAI_BT_FAILURE;
            }
        }
        node->running_child = 0;
        return GAI_BT_SUCCESS;

    case GAI_BT_SELECTOR:
        for (int i = node->running_child; i < node->child_count; i++) {
            gai_bt_status status = tick_node(bt, node->children[i], context);
            if (status == GAI_BT_RUNNING) {
                node->running_child = i;
                return GAI_BT_RUNNING;
            }
            if (status == GAI_BT_SUCCESS) {
                node->running_child = 0;
                return GAI_BT_SUCCESS;
            }
        }
        node->running_child = 0;
        return GAI_BT_FAILURE;

    case GAI_BT_INVERTER:
        if (node->child_count == 0) {
            return GAI_BT_FAILURE;
        } else {
            gai_bt_status status = tick_node(bt, node->children[0], context);
            if (status == GAI_BT_SUCCESS) {
                return GAI_BT_FAILURE;
            }
            if (status == GAI_BT_FAILURE) {
                return GAI_BT_SUCCESS;
            }
            return GAI_BT_RUNNING;
        }
    }
    return GAI_BT_FAILURE;
}

gai_bt_status gai_bt_tick(gai_bt *bt, void *context)
{
    if (bt->root < 0) {
        return GAI_BT_FAILURE;
    }
    return tick_node(bt, bt->root, context);
}

const char *gai_bt_status_name(gai_bt_status status)
{
    switch (status) {
    case GAI_BT_SUCCESS: return "SUCCESS";
    case GAI_BT_FAILURE: return "FAILURE";
    case GAI_BT_RUNNING: return "RUNNING";
    }
    return "?";
}
```

`tick_node` calls itself for the children: this is **recursion**, the natural way to walk a tree. Its depth is the height of the tree, which is small.

## Step 3: The test

Create `tests/test_bt.c`:

```c
/*
 * test_bt.c - Tests for the behavior tree.
 */
#include "gameai/bt.h"
#include "test.h"

typedef struct {
    int sees_enemy;
    int attack_calls;
    int patrol_frames; /* frames still needed to finish the patrol */
    int patrol_calls;
} guard;

static gai_bt_status sees_enemy(void *context)
{
    return ((guard *)context)->sees_enemy ? GAI_BT_SUCCESS : GAI_BT_FAILURE;
}

static gai_bt_status attack(void *context)
{
    ((guard *)context)->attack_calls++;
    return GAI_BT_SUCCESS;
}

static gai_bt_status patrol(void *context)
{
    guard *g = context;
    g->patrol_calls++;
    if (g->patrol_frames > 0) {
        g->patrol_frames--;
        return GAI_BT_RUNNING;
    }
    return GAI_BT_SUCCESS;
}

int main(void)
{
    /* root (selector)
     *   +-- combat (sequence): sees_enemy -> attack
     *   +-- patrol                                     */
    gai_bt bt;
    gai_bt_init(&bt);
    int root = gai_bt_add_selector(&bt, "root");
    int combat = gai_bt_add_sequence(&bt, "combat");
    int see = gai_bt_add_leaf(&bt, "sees_enemy", sees_enemy);
    int hit = gai_bt_add_leaf(&bt, "attack", attack);
    int walk = gai_bt_add_leaf(&bt, "patrol", patrol);
    CHECK(gai_bt_add_child(&bt, root, combat) == 0);
    CHECK(gai_bt_add_child(&bt, combat, see) == 0);
    CHECK(gai_bt_add_child(&bt, combat, hit) == 0);
    CHECK(gai_bt_add_child(&bt, root, walk) == 0);
    CHECK(bt.root == root);

    /* Leaves cannot have children. */
    CHECK(gai_bt_add_child(&bt, walk, see) == -1);

    guard g = { 0, 0, 2, 0 };

    /* No enemy: combat fails, patrol runs for two frames, then succeeds. */
    CHECK(gai_bt_tick(&bt, &g) == GAI_BT_RUNNING);
    CHECK(gai_bt_tick(&bt, &g) == GAI_BT_RUNNING);
    CHECK(gai_bt_tick(&bt, &g) == GAI_BT_SUCCESS);
    CHECK(g.patrol_calls == 3);
    CHECK(g.attack_calls == 0);

    /* Enemy visible: the combat branch wins. */
    g.sees_enemy = 1;
    CHECK(gai_bt_tick(&bt, &g) == GAI_BT_SUCCESS);
    CHECK(g.attack_calls == 1);

    /* Inverter turns SUCCESS into FAILURE. */
    gai_bt inv;
    gai_bt_init(&inv);
    int not_node = gai_bt_add_inverter(&inv, "not");
    int leaf = gai_bt_add_leaf(&inv, "sees_enemy", sees_enemy);
    CHECK(gai_bt_add_child(&inv, not_node, leaf) == 0);
    CHECK(gai_bt_add_child(&inv, not_node, leaf) == -1); /* only one child */
    CHECK(gai_bt_tick(&inv, &g) == GAI_BT_FAILURE);
    g.sees_enemy = 0;
    CHECK(gai_bt_tick(&inv, &g) == GAI_BT_SUCCESS);

    TEST_REPORT("bt");
}
```

## Step 4: The demo

Create `demos/demo_bt.c`:

```c
/*
 * demo_bt.c - A worker robot controlled by a behavior tree.
 *
 * Tree:
 *   root (selector)
 *     +-- recharge (sequence): battery_low? -> go_to_charger -> charge
 *     +-- work     (sequence): has_task?    -> do_task
 *     +-- idle
 *
 * The battery drains while working. When it is low, the recharge branch
 * takes over because it is the first child of the selector.
 */
#include <stdio.h>

#include "gameai/bt.h"

typedef struct {
    float battery;       /* 0..100                    */
    int   at_charger;
    int   tasks_left;
    int   task_progress; /* frames spent on this task */
    const char *last_action;
} robot;

static gai_bt_status battery_low(void *c)
{
    robot *r = c;
    /* Stay in "low" mode until fully charged, otherwise the robot would
     * leave the charger at 31 %. */
    return (r->battery < 30.0f || (r->at_charger && r->battery < 100.0f))
               ? GAI_BT_SUCCESS : GAI_BT_FAILURE;
}

static gai_bt_status go_to_charger(void *c)
{
    robot *r = c;
    r->last_action = "go_to_charger";
    if (!r->at_charger) {
        r->at_charger = 1; /* one frame of walking, to keep the demo short */
        return GAI_BT_RUNNING;
    }
    return GAI_BT_SUCCESS;
}

static gai_bt_status charge(void *c)
{
    robot *r = c;
    r->last_action = "charge";
    r->battery += 25.0f;
    if (r->battery >= 100.0f) {
        r->battery = 100.0f;
        r->at_charger = 0;
        return GAI_BT_SUCCESS;
    }
    return GAI_BT_RUNNING;
}

static gai_bt_status has_task(void *c)
{
    return ((robot *)c)->tasks_left > 0 ? GAI_BT_SUCCESS : GAI_BT_FAILURE;
}

static gai_bt_status do_task(void *c)
{
    robot *r = c;
    r->last_action = "do_task";
    r->battery -= 12.0f;
    if (++r->task_progress < 3) {
        return GAI_BT_RUNNING;
    }
    r->task_progress = 0;
    r->tasks_left--;
    return GAI_BT_SUCCESS;
}

static gai_bt_status idle(void *c)
{
    ((robot *)c)->last_action = "idle";
    return GAI_BT_SUCCESS;
}

int main(void)
{
    gai_bt bt;
    gai_bt_init(&bt);
    int root = gai_bt_add_selector(&bt, "root");
    int recharge = gai_bt_add_sequence(&bt, "recharge");
    int work = gai_bt_add_sequence(&bt, "work");
    gai_bt_add_child(&bt, root, recharge);
    gai_bt_add_child(&bt, recharge, gai_bt_add_leaf(&bt, "battery_low", battery_low));
    gai_bt_add_child(&bt, recharge, gai_bt_add_leaf(&bt, "go_to_charger", go_to_charger));
    gai_bt_add_child(&bt, recharge, gai_bt_add_leaf(&bt, "charge", charge));
    gai_bt_add_child(&bt, root, work);
    gai_bt_add_child(&bt, work, gai_bt_add_leaf(&bt, "has_task", has_task));
    gai_bt_add_child(&bt, work, gai_bt_add_leaf(&bt, "do_task", do_task));
    gai_bt_add_child(&bt, root, gai_bt_add_leaf(&bt, "idle", idle));

    robot r = { 60.0f, 0, 4, 0, "" };
    printf("frame  action          status   battery  tasks_left\n");
    for (int frame = 1; frame <= 22; frame++) {
        gai_bt_status s = gai_bt_tick(&bt, &r);
        printf("%5d  %-14s  %-7s  %6.1f  %d\n", frame, r.last_action,
               gai_bt_status_name(s), r.battery, r.tasks_left);
    }
    return 0;
}
```

`gai_bt_add_child(&bt, recharge, gai_bt_add_leaf(...))` creates the leaf and attaches it in one line, because `gai_bt_add_leaf` returns the new node's index.

## Step 5: Build and run

```bash
make test
./build/demos/demo_bt
```

Expected test result:

```text
astar            17 checks, 0 failed
bt               17 checks, 0 failed
fsm              9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text
frame  action          status   battery  tasks_left
    1  do_task         RUNNING    48.0  4
    2  do_task         RUNNING    36.0  4
    3  do_task         SUCCESS    24.0  3
    4  go_to_charger   RUNNING    24.0  3
    5  charge          RUNNING    49.0  3
    6  charge          RUNNING    74.0  3
    7  charge          RUNNING    99.0  3
    8  charge          SUCCESS   100.0  3
    9  do_task         RUNNING    88.0  3
   10  do_task         RUNNING    76.0  3
   11  do_task         SUCCESS    64.0  2
   12  do_task         RUNNING    52.0  2
   13  do_task         RUNNING    40.0  2
   14  do_task         SUCCESS    28.0  1
   15  go_to_charger   RUNNING    28.0  1
   16  charge          RUNNING    53.0  1
   17  charge          RUNNING    78.0  1
   18  charge          SUCCESS   100.0  1
   19  do_task         RUNNING    88.0  1
   20  do_task         RUNNING    76.0  1
   21  do_task         SUCCESS    64.0  0
   22  idle            SUCCESS    64.0  0
```

How to read the output: one line per tick. `action` is the last leaf action that ran, `status` is what the whole tree returned, `battery` is the charge in percent after the tick and `tasks_left` is the number of tasks still to do. Example: in frames 1–3 the robot works (each task takes 3 frames and 12 % battery per frame); at frame 4 the battery is at 24 %, below 30 %, so the first branch of the root selector (`recharge`) takes over; after charging to 100 % (frame 8) work resumes; with no tasks left (frame 22) only `idle` remains.

## Summary

Behavior trees scale to many behaviors by composition. The next lesson shows a third way to decide: scoring every option with utility AI.
