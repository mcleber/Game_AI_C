<a id="top"></a>

# Documentation

[← Back to README](../README.md)

Each document describes the design of a module: concepts, interface, expected behavior and expected output.

## Contents

- [General](#general)
- [Library modules](#library-modules)
- [Godot integration](#godot-integration)

## General

| Document | Content |
|---|---|
| [Getting started](getting_started.md) | Requirements, build, tests, demos and the Godot demo |
| [Architecture](architecture.md) | Repository layout, conventions, build system and test framework |

## Library modules

| Document | Module | Technique |
|---|---|---|
| [Vectors](vec2.md) | `vec2` | 2D vector math |
| [Random numbers](rng.md) | `rng` | Repeatable pseudo-random numbers |
| [Finite state machine](fsm.md) | `fsm` | State-based behavior |
| [Steering behaviors](steering.md) | `steering` | Seek, flee, arrive, pursue, evade, wander |
| [Path finding](pathfinding.md) | `grid`, `astar` | A* on a tile grid |
| [Behavior tree](behavior_tree.md) | `bt` | Hierarchical decisions |
| [Utility AI](utility_ai.md) | `utility` | Score-based action selection |
| [Neural network](neural_network.md) | `nn` | Multilayer perceptron with backpropagation |
| [Neuroevolution](neuroevolution.md) | `evolve` | Genetic algorithm for neural networks |

## Godot integration

| Document | Content |
|---|---|
| [GDExtension bridge](godot_extension.md) | How the C library is exposed to Godot 4.7 |
| [Godot nodes](godot_nodes.md) | `SteeringAgent2D`, `GuardAgent2D` and the demo project |

---

[↑ Back to top](#top)

[← Back to README](../README.md)
