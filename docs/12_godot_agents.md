# Lesson 12 — AI nodes in Godot

## Contents

- [Goal](#goal)
- [Step 1: The steering node header](#step-1-the-steering-node-header)
- [Step 2: The steering node](#step-2-the-steering-node)
- [Step 3: The guard node header](#step-3-the-guard-node-header)
- [Step 4: The guard node](#step-4-the-guard-node)
- [Step 5: Register the nodes](#step-5-register-the-nodes)
- [Step 6: The Godot project](#step-6-the-godot-project)
- [Step 7: Build, import and play](#step-7-build-import-and-play)
- [Step 8: Automatic check](#step-8-automatic-check)
- [Using the nodes in other projects](#using-the-nodes-in-other-projects)
- [Next steps](#next-steps)

## Goal

Create two Godot nodes whose AI runs in C:

| Node | Uses | Properties |
|---|---|---|
| `SteeringAgent2D` | lesson 05 | `behavior` (0 seek, 1 flee, 2 arrive, 3 pursue, 4 evade, 5 wander), `target`, `target_velocity`, `max_speed`, `max_force`, `slowing_radius`, `velocity` (read-only) |
| `GuardAgent2D` | lessons 04 and 05 | `patrol_a`, `patrol_b`, `player_position`, `speed`, `sight_radius`, `state` (read-only: 0 PATROL, 1 CHASE, 2 RETURN) |

Both extend `Node2D`, so they can be placed, moved and given children (a sprite, a polygon) like any 2D node.

## Step 1: The steering node header

Create `godot/extension/src/steering_agent_2d.h`:

```c
/*
 * steering_agent_2d.h - Godot node "SteeringAgent2D".
 *
 * A Node2D that moves itself every frame with one steering behavior from
 * the core library (seek, flee, arrive, pursue, evade or wander).
 * GDScript sets "target" (and "target_velocity" for pursue/evade); the
 * node does the rest.
 */
#ifndef STEERING_AGENT_2D_H
#define STEERING_AGENT_2D_H

void steering_agent_2d_register(void);

#endif /* STEERING_AGENT_2D_H */
```

## Step 2: The steering node

Create `godot/extension/src/steering_agent_2d.c`:

```c
/*
 * steering_agent_2d.c - Implementation of the SteeringAgent2D node.
 */
#include <math.h>
#include <stddef.h>

#include "gameai/steering.h"
#include "gd_api.h"
#include "gd_class.h"
#include "steering_agent_2d.h"

/* Values of the "behavior" property. */
enum {
    BEHAVIOR_SEEK = 0,
    BEHAVIOR_FLEE = 1,
    BEHAVIOR_ARRIVE = 2,
    BEHAVIOR_PURSUE = 3,
    BEHAVIOR_EVADE = 4,
    BEHAVIOR_WANDER = 5
};

typedef struct {
    GDExtensionObjectPtr object; /* must be first (see gd_class.h) */

    /* Properties visible in Godot. */
    int64_t   behavior;
    GdVector2 target;
    GdVector2 target_velocity;
    double    max_speed;
    double    max_force;
    double    slowing_radius;
    GdVector2 velocity; /* read-only */

    /* Internal state. */
    gai_agent agent;
    gai_rng   rng;
} SteeringAgent2D;

static void construct(void *p)
{
    SteeringAgent2D *self = p;
    self->behavior = BEHAVIOR_ARRIVE;
    self->max_speed = 200.0;
    self->max_force = 400.0;
    self->slowing_radius = 100.0;
    gai_agent_init(&self->agent, gai_vec2_make(0.0f, 0.0f), 200.0f, 400.0f);
    /* Different seed per node, taken from its memory address. */
    gai_rng_seed(&self->rng, (uint32_t)(uintptr_t)p);
}

static void process(void *p, double delta)
{
    SteeringAgent2D *self = p;
    gai_agent *agent = &self->agent;

    /* The node may have been moved by the editor or a script, so the
     * position is always read from Godot. The velocity is kept here. */
    GdVector2 position = gd_node2d_get_position(self->object);
    agent->position = gai_vec2_make(position.x, position.y);
    agent->max_speed = (float)self->max_speed;
    agent->max_force = (float)self->max_force;

    gai_vec2 target = gai_vec2_make(self->target.x, self->target.y);
    gai_vec2 target_velocity = gai_vec2_make(self->target_velocity.x, self->target_velocity.y);
    gai_vec2 force;

    switch (self->behavior) {
    case BEHAVIOR_SEEK:   force = gai_steer_seek(agent, target); break;
    case BEHAVIOR_FLEE:   force = gai_steer_flee(agent, target); break;
    case BEHAVIOR_PURSUE: force = gai_steer_pursue(agent, target, target_velocity); break;
    case BEHAVIOR_EVADE:  force = gai_steer_evade(agent, target, target_velocity); break;
    case BEHAVIOR_WANDER: force = gai_steer_wander(agent, &self->rng, 60.0f, 30.0f, 0.3f); break;
    case BEHAVIOR_ARRIVE:
    default:
        force = gai_steer_arrive(agent, target, (float)self->slowing_radius);
        break;
    }
    gai_agent_integrate(agent, force, (float)delta);

    position.x = agent->position.x;
    position.y = agent->position.y;
    gd_node2d_set_position(self->object, position);

    self->velocity.x = agent->velocity.x;
    self->velocity.y = agent->velocity.y;
    if (gai_vec2_length(agent->velocity) > 1.0f) {
        /* Face the direction of movement. */
        gd_node2d_set_rotation(self->object, atan2(agent->velocity.y, agent->velocity.x));
    }
}

static const GdClassInfo info = {
    .name = "SteeringAgent2D",
    .parent = "Node2D",
    .size = sizeof(SteeringAgent2D),
    .construct = construct,
    .destruct = NULL,
    .process = process,
};

void steering_agent_2d_register(void)
{
    gd_register_class(&info);
    gd_bind_field(&info, "behavior", GD_FIELD_INT, offsetof(SteeringAgent2D, behavior), false);
    gd_bind_field(&info, "target", GD_FIELD_VECTOR2, offsetof(SteeringAgent2D, target), false);
    gd_bind_field(&info, "target_velocity", GD_FIELD_VECTOR2, offsetof(SteeringAgent2D, target_velocity), false);
    gd_bind_field(&info, "max_speed", GD_FIELD_FLOAT, offsetof(SteeringAgent2D, max_speed), false);
    gd_bind_field(&info, "max_force", GD_FIELD_FLOAT, offsetof(SteeringAgent2D, max_force), false);
    gd_bind_field(&info, "slowing_radius", GD_FIELD_FLOAT, offsetof(SteeringAgent2D, slowing_radius), false);
    gd_bind_field(&info, "velocity", GD_FIELD_VECTOR2, offsetof(SteeringAgent2D, velocity), true);
}
```

Points to notice:

- The struct starts with `object`, as `gd_class.h` requires. Every property is a plain struct field; `steering_agent_2d_register` exposes it with one `gd_bind_field` line.
- `process` reads the position from Godot every frame, because a script or the physics may have moved the node; the velocity is kept in C between frames.
- `atan2(y, x)` gives the angle of the velocity, so the node turns to face where it moves.
- The random seed comes from the struct's memory address (`uintptr_t` is an integer big enough to hold a pointer), so two wandering agents do not move in sync.

## Step 3: The guard node header

Create `godot/extension/src/guard_agent_2d.h`:

```c
/*
 * guard_agent_2d.h - Godot node "GuardAgent2D".
 *
 * A Node2D driven by a finite state machine from the core library:
 *   0 PATROL - walks between patrol_a and patrol_b;
 *   1 CHASE  - runs after player_position while it is in sight;
 *   2 RETURN - walks back to patrol_a after losing the player.
 * GDScript updates "player_position" every frame and can read "state".
 */
#ifndef GUARD_AGENT_2D_H
#define GUARD_AGENT_2D_H

void guard_agent_2d_register(void);

#endif /* GUARD_AGENT_2D_H */
```

## Step 4: The guard node

Create `godot/extension/src/guard_agent_2d.c`:

```c
/*
 * guard_agent_2d.c - Implementation of the GuardAgent2D node.
 */
#include <stddef.h>

#include "gameai/fsm.h"
#include "gameai/steering.h"
#include "gd_api.h"
#include "gd_class.h"
#include "guard_agent_2d.h"

enum { PATROL, CHASE, RETURN, STATE_COUNT };

#define ARRIVED_DISTANCE 4.0f  /* pixels */
#define CHASE_SPEED_FACTOR 1.5f

typedef struct {
    GDExtensionObjectPtr object; /* must be first (see gd_class.h) */

    /* Properties visible in Godot. */
    GdVector2 patrol_a;
    GdVector2 patrol_b;
    GdVector2 player_position;
    double    speed;
    double    sight_radius;
    int64_t   state; /* read-only */

    /* Internal state. */
    gai_agent agent;
    gai_fsm   fsm;
    gai_vec2  force;      /* steering chosen by the current state */
    int       going_to_b;
    int       started;
} GuardAgent2D;

static gai_vec2 to_vec(GdVector2 v)
{
    return gai_vec2_make(v.x, v.y);
}

static int sees_player(const GuardAgent2D *g)
{
    return gai_vec2_distance(g->agent.position, to_vec(g->player_position)) < (float)g->sight_radius;
}

static int patrol_update(void *context, float dt)
{
    GuardAgent2D *g = context;
    (void)dt;
    gai_vec2 goal = to_vec(g->going_to_b ? g->patrol_b : g->patrol_a);
    g->agent.max_speed = (float)g->speed;
    g->force = gai_steer_arrive(&g->agent, goal, 40.0f);
    if (gai_vec2_distance(g->agent.position, goal) < ARRIVED_DISTANCE) {
        g->going_to_b = !g->going_to_b;
    }
    return sees_player(g) ? CHASE : PATROL;
}

static int chase_update(void *context, float dt)
{
    GuardAgent2D *g = context;
    (void)dt;
    g->agent.max_speed = (float)g->speed * CHASE_SPEED_FACTOR;
    g->force = gai_steer_seek(&g->agent, to_vec(g->player_position));
    /* Gives up when the player is twice the sight radius away. */
    float distance = gai_vec2_distance(g->agent.position, to_vec(g->player_position));
    return (distance > 2.0f * (float)g->sight_radius) ? RETURN : CHASE;
}

static int return_update(void *context, float dt)
{
    GuardAgent2D *g = context;
    (void)dt;
    gai_vec2 home = to_vec(g->patrol_a);
    g->agent.max_speed = (float)g->speed;
    g->force = gai_steer_arrive(&g->agent, home, 40.0f);
    if (sees_player(g)) {
        return CHASE;
    }
    if (gai_vec2_distance(g->agent.position, home) < ARRIVED_DISTANCE) {
        g->going_to_b = 1;
        return PATROL;
    }
    return RETURN;
}

static const gai_fsm_state states[STATE_COUNT] = {
    [PATROL] = { "PATROL", NULL, patrol_update, NULL },
    [CHASE]  = { "CHASE",  NULL, chase_update,  NULL },
    [RETURN] = { "RETURN", NULL, return_update, NULL },
};

static void construct(void *p)
{
    GuardAgent2D *self = p;
    self->speed = 120.0;
    self->sight_radius = 150.0;
    self->state = PATROL;
    self->going_to_b = 1;
    gai_agent_init(&self->agent, gai_vec2_make(0.0f, 0.0f), 120.0f, 600.0f);
}

static void process(void *p, double delta)
{
    GuardAgent2D *self = p;

    GdVector2 position = gd_node2d_get_position(self->object);
    self->agent.position = gai_vec2_make(position.x, position.y);

    /* The machine starts on the first frame, after GDScript and the
     * scene file have set the properties. */
    if (!self->started) {
        gai_fsm_init(&self->fsm, states, STATE_COUNT, PATROL, self);
        self->started = 1;
    }

    gai_fsm_update(&self->fsm, (float)delta);
    self->state = self->fsm.current;
    gai_agent_integrate(&self->agent, self->force, (float)delta);

    position.x = self->agent.position.x;
    position.y = self->agent.position.y;
    gd_node2d_set_position(self->object, position);
}

static const GdClassInfo info = {
    .name = "GuardAgent2D",
    .parent = "Node2D",
    .size = sizeof(GuardAgent2D),
    .construct = construct,
    .destruct = NULL,
    .process = process,
};

void guard_agent_2d_register(void)
{
    gd_register_class(&info);
    gd_bind_field(&info, "patrol_a", GD_FIELD_VECTOR2, offsetof(GuardAgent2D, patrol_a), false);
    gd_bind_field(&info, "patrol_b", GD_FIELD_VECTOR2, offsetof(GuardAgent2D, patrol_b), false);
    gd_bind_field(&info, "player_position", GD_FIELD_VECTOR2, offsetof(GuardAgent2D, player_position), false);
    gd_bind_field(&info, "speed", GD_FIELD_FLOAT, offsetof(GuardAgent2D, speed), false);
    gd_bind_field(&info, "sight_radius", GD_FIELD_FLOAT, offsetof(GuardAgent2D, sight_radius), false);
    gd_bind_field(&info, "state", GD_FIELD_INT, offsetof(GuardAgent2D, state), true);
}
```

This is the guard of lesson 04, now with steering: each FSM state only **chooses** a steering force (arrive at a patrol point, seek the player, arrive home), and `process` applies it. The FSM context is the node's own struct, which never moves in memory while the node exists. The machine starts on the first frame rather than in the constructor, because the properties from the scene file are applied after construction.

## Step 5: Register the nodes

Replace `godot/extension/src/gameai_extension.c` with its final version:

```c
/*
 * gameai_extension.c - Entry point of the Godot extension.
 *
 * Godot loads libgameai_godot.so and calls gameai_library_init(), the
 * function named by "entry_symbol" in gameai.gdextension. Godot then calls
 * initialize() once per initialization level (core, servers, scene,
 * editor). Node classes are registered at the SCENE level.
 */
#include "gd_api.h"
#include "guard_agent_2d.h"
#include "steering_agent_2d.h"

static void initialize(void *userdata, GDExtensionInitializationLevel level)
{
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) {
        return;
    }
    gd_api_load_methods();
    steering_agent_2d_register();
    guard_agent_2d_register();
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level)
{
    (void)userdata;
    (void)level;
    /* Godot unregisters the classes by itself. */
}

GD_EXPORT GDExtensionBool gameai_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
                                              GDExtensionClassLibraryPtr library,
                                              GDExtensionInitialization *init)
{
    gd_api_load(get_proc_address, library);
    init->initialize = initialize;
    init->deinitialize = deinitialize;
    init->userdata = NULL;
    init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    return true;
}
```

## Step 6: The Godot project

Create the four project files below. The scene could also be built with the Godot editor; it is given as text so that the result is exactly the one described here.

`godot/project/project.godot` (project settings):

```ini
; Godot project file for the Game AI in C demo.

config_version=5

[application]

config/name="Game AI in C - Demo"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.7")

[display]

window/size/viewport_width=1024
window/size/viewport_height=600
```

`godot/project/gameai.gdextension` (tells Godot which library to load and which function to call):

```ini
; Tells Godot how to load the C extension.

[configuration]

entry_symbol = "gameai_library_init"
compatibility_minimum = "4.7"

[libraries]

linux.debug.x86_64 = "res://bin/libgameai_godot.so"
linux.release.x86_64 = "res://bin/libgameai_godot.so"
```

`compatibility_minimum = "4.7"` stops older Godot versions from loading a library that needs 4.7 functions.

`godot/project/main.tscn` (the scene: three steering agents, a guard, a grey patrol line and two labels):

```ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://main.gd" id="1"]

[node name="Main" type="Node2D"]
script = ExtResource("1")

[node name="PatrolLine" type="Line2D" parent="."]
points = PackedVector2Array(300, 450, 750, 450)
width = 2.0
default_color = Color(0.4, 0.4, 0.4, 1)

[node name="Follower" type="SteeringAgent2D" parent="."]
position = Vector2(100, 100)
behavior = 2
max_speed = 250.0
slowing_radius = 120.0

[node name="Body" type="Polygon2D" parent="Follower"]
color = Color(0.3, 0.7, 1, 1)
polygon = PackedVector2Array(14, 0, -10, -8, -10, 8)

[node name="Pursuer" type="SteeringAgent2D" parent="."]
position = Vector2(900, 100)
behavior = 3
max_speed = 180.0

[node name="Body" type="Polygon2D" parent="Pursuer"]
color = Color(1, 0.5, 0.2, 1)
polygon = PackedVector2Array(14, 0, -10, -8, -10, 8)

[node name="Wanderer" type="SteeringAgent2D" parent="."]
position = Vector2(500, 250)
behavior = 5
max_speed = 80.0
max_force = 200.0

[node name="Body" type="Polygon2D" parent="Wanderer"]
color = Color(0.6, 0.9, 0.4, 1)
polygon = PackedVector2Array(14, 0, -10, -8, -10, 8)

[node name="Guard" type="GuardAgent2D" parent="."]
position = Vector2(300, 450)
patrol_a = Vector2(300, 450)
patrol_b = Vector2(750, 450)
speed = 110.0
sight_radius = 140.0

[node name="Body" type="Polygon2D" parent="Guard"]
color = Color(0.9, 0.2, 0.3, 1)
polygon = PackedVector2Array(-10, -10, 10, -10, 10, 10, -10, 10)

[node name="Help" type="Label" parent="."]
offset_left = 10.0
offset_top = 10.0
offset_right = 700.0
offset_bottom = 90.0
text = "Blue: arrive at the mouse.  Orange: pursue blue.  Green: wander.
Red square: guard (FSM). Move the mouse near the grey line."

[node name="GuardState" type="Label" parent="."]
offset_left = 10.0
offset_top = 560.0
offset_right = 400.0
offset_bottom = 590.0
```

`type="SteeringAgent2D"` uses the class registered by the C code exactly like a built-in node type, and properties such as `behavior = 3` are the fields bound in step 2.

`godot/project/main.gd` (the script of the root node, which tells the agents where things are):

```gdscript
# main.gd - Feeds the C agents with game information every frame.
#
# The AI itself runs in C (SteeringAgent2D and GuardAgent2D). This script
# only tells the agents where things are.
#
# Self-test (no window, prints results and quits):
#   godot --headless --fixed-fps 60 --path godot/project -- --selftest
extends Node2D

const STATE_NAMES := ["PATROL", "CHASE", "RETURN"]

@onready var follower: SteeringAgent2D = $Follower
@onready var pursuer: SteeringAgent2D = $Pursuer
@onready var wanderer: SteeringAgent2D = $Wanderer
@onready var guard: GuardAgent2D = $Guard
@onready var guard_label: Label = $GuardState

var selftest := false
var frame := 0
var time := 0.0
var seen_states := {}


func _ready() -> void:
	selftest = "--selftest" in OS.get_cmdline_user_args()


func _process(delta: float) -> void:
	var player := get_global_mouse_position()
	if selftest:
		player = scripted_player(time)

	follower.target = player
	pursuer.target = follower.position
	pursuer.target_velocity = follower.velocity
	guard.player_position = player

	# Keep the wanderer on screen: if it leaves, put it back in the middle.
	if not get_viewport_rect().has_point(wanderer.position):
		wanderer.position = Vector2(512, 300)

	guard_label.text = "Guard state: " + STATE_NAMES[guard.state]

	if selftest:
		run_selftest_step(player)
	frame += 1
	time += delta


# A fake "mouse" for the self-test: rests near the guard's line, then
# leaves to the top-right corner.
func scripted_player(t: float) -> Vector2:
	if t < 4.0:
		return Vector2(520, 420)
	return Vector2(1000, 20)


func run_selftest_step(player: Vector2) -> void:
	seen_states[STATE_NAMES[guard.state]] = true
	if frame % 60 == 0:
		print("frame %4d  guard %-6s at %s  follower at %s" % [
			frame, STATE_NAMES[guard.state], guard.position.round(),
			follower.position.round()])
	if frame == 900:
		var ok := follower.position.distance_to(player) < 10.0 \
			and seen_states.has("CHASE") and seen_states.has("RETURN") \
			and wanderer.position != Vector2(500, 250)
		print("states seen: ", seen_states.keys())
		print("SELFTEST ", "PASSED" if ok else "FAILED")
		get_tree().quit(0 if ok else 1)
```

GDScript only passes information (mouse position, positions and velocities of other agents); all decisions and movement run in C. `@onready var follower: SteeringAgent2D = $Follower` declares a typed variable, so its property accesses use ptrcall.

## Step 7: Build, import and play

```bash
make godot
godot --headless --path godot/project --import
godot --path godot/project
```

The second command imports the project once: it registers `gameai.gdextension` in the project's `.godot/` folder (a cache that Godot rebuilds when needed and that `.gitignore` excludes). Without this step Godot does not know the C classes yet and the scene fails to load.

Known behavior: in the tests made for this course with Godot 4.7.2, the very first import of a project that contains a GDExtension registering classes ends with `Aborted` (exit code 134) after the import has finished. The same happens with a minimal class registered exactly as in the official C example, so it is not caused by the course code. The `.godot/` folder is complete and every later run works normally. Opening the editor for the first time may likewise end with a crash when the editor is closed.

The third command runs the game in a window:

- blue triangle: **arrive** at the mouse pointer;
- orange triangle: **pursue** the blue one, aiming at where it will be;
- green triangle: **wander**;
- red square: the **guard**. It patrols the grey line; moving the mouse close to it starts a CHASE, moving the mouse far away makes it RETURN. The label at the bottom shows its state.

To open the project in the editor instead: `godot -e --path godot/project`, then press `F5` to play. After every `make godot`, Godot must be restarted to load the new library.

## Step 8: Automatic check

The script has a self-test mode that replaces the mouse with a scripted path, runs 900 frames without a window and checks the results:

```bash
godot --headless --fixed-fps 60 --path godot/project -- --selftest
```

`--fixed-fps 60` makes every frame last exactly 1/60 s, so the run is repeatable. Everything after `--` is passed to the script (`OS.get_cmdline_user_args()`). Expected output:

```text
Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org

frame    0  guard PATROL at (300.0, 450.0)  follower at (100.0, 100.0)
frame   60  guard PATROL at (341.0, 450.0)  follower at (175.0, 157.0)
frame  120  guard CHASE  at (431.0, 446.0)  follower at (328.0, 274.0)
frame  180  guard CHASE  at (546.0, 413.0)  follower at (505.0, 409.0)
frame  240  guard CHASE  at (527.0, 413.0)  follower at (582.0, 467.0)
frame  300  guard RETURN at (445.0, 441.0)  follower at (643.0, 400.0)
frame  360  guard RETURN at (345.0, 454.0)  follower at (774.0, 260.0)
frame  420  guard RETURN at (269.0, 453.0)  follower at (931.0, 93.0)
frame  480  guard RETURN at (284.0, 448.0)  follower at (1046.0, -29.0)
frame  540  guard PATROL at (332.0, 448.0)  follower at (1037.0, -19.0)
frame  600  guard PATROL at (417.0, 448.0)  follower at (992.0, 28.0)
frame  660  guard PATROL at (518.0, 449.0)  follower at (985.0, 36.0)
frame  720  guard PATROL at (624.0, 449.0)  follower at (999.0, 21.0)
frame  780  guard PATROL at (733.0, 450.0)  follower at (1005.0, 14.0)
frame  840  guard PATROL at (770.0, 450.0)  follower at (1002.0, 18.0)
frame  900  guard PATROL at (714.0, 450.0)  follower at (999.0, 22.0)
states seen: ["PATROL", "CHASE", "RETURN"]
SELFTEST PASSED
```

How to read the output: every 60 frames (one simulated second) the line shows the guard's state and position and the follower's position, in pixels, rounded. The fake mouse rests at (520, 420), near the patrol line, for 4 seconds: the guard sees it (CHASE from about frame 120). Then the fake mouse jumps to (1000, 20): the follower travels there and the guard gives up (RETURN), walks home to (300, 450) and patrols again. The test passes when the follower ends within 10 pixels of the mouse, the guard went through CHASE and RETURN, and the wanderer moved.

## Using the nodes in other projects

1. Copy `godot/project/gameai.gdextension` and `godot/project/bin/libgameai_godot.so` into the other project, keeping the `bin/` folder.
2. Open the project in the editor; `SteeringAgent2D` and `GuardAgent2D` appear in the **Create New Node** dialog.
3. Set `target` (or `player_position`) from a script every frame, as `main.gd` does.

## Next steps

Ideas to extend the course, each using modules that already exist:

- A `PathAgent2D` node: run `gai_astar_find` on a grid that matches a TileMap, then follow the cells with arrive.
- A node driven by a behavior tree (lesson 07) or by utility AI (lesson 08).
- A Pong scene in Godot whose paddle uses a network evolved in lesson 10 (save the champion's parameters to a file and load them in the node).
