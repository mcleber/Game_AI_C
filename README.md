<a id="top"></a>

# Game AI in C

![Platform](https://img.shields.io/badge/Platform-Ubuntu%2026.04-E95420?logo=ubuntu&logoColor=white)
![Engine](https://img.shields.io/badge/Engine-Godot%204.7-478CBF?logo=godotengine&logoColor=white)
![IDE](https://img.shields.io/badge/IDE-VS%20Code-007ACC?logo=visualstudiocode&logoColor=white)
![Language](https://img.shields.io/badge/Language-C11-A8B9CC?logo=c&logoColor=white)
![Compiler](https://img.shields.io/badge/Compiler-GCC-555555?logo=gnu&logoColor=white)
![Build](https://img.shields.io/badge/Build-Make-6D00CC)
![License](https://img.shields.io/badge/License-MIT-green)

A step-by-step course on artificial intelligence for games, written in plain C, with a bridge that runs the AI inside the Godot engine.

## Contents

- [About](#about)
- [What the lessons build](#what-the-lessons-build)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Documents](#documents)
- [Repository structure](#repository-structure)
- [Design choices](#design-choices)
- [Credits and references](#credits-and-references)
- [License](#license)

## About

The course starts from an empty library and adds one AI technique per lesson. Every lesson contains the complete code to type, explains it, and ends with a build command and the expected output. The final lessons connect the library to Godot 4.7 through a GDExtension written directly in C, without the C++ helper library (godot-cpp).

The AI library uses only the C standard library. It does not depend on Godot, so it can also be used with other engines and frameworks (SFML, SDL, raylib).

## What the lessons build

| Module | Technique | Lesson |
|---|---|---|
| `vec2` | 2D vector math | 02 |
| `rng` | Repeatable random numbers (xorshift32, normal distribution) | 03 |
| `fsm` | Finite state machine | 04 |
| `steering` | Seek, flee, arrive, pursue, evade, wander | 05 |
| `grid`, `astar` | A* path finding on a tile grid, 4 or 8 directions | 06 |
| `bt` | Behavior tree: sequence, selector, inverter, leaves | 07 |
| `utility` | Utility AI with response curves | 08 |
| `nn` | Multilayer perceptron with backpropagation | 09 |
| `evolve` | Genetic algorithm for neuroevolution | 10 |
| Godot bridge | Class registration and property binding in C | 11 |
| `SteeringAgent2D`, `GuardAgent2D` | Godot nodes driven by the C library, and a demo scene | 12 |

Each module has a test program in `tests/`, and most have a terminal demo in `demos/` (including a Pong player trained by neuroevolution).

## Requirements

- Ubuntu (developed on Ubuntu 26.04 LTS) with `build-essential` (GCC and make) and `git`.
- Godot 4.7 or later, standard build (lessons 11 and 12 only).

Lesson 00 covers the installation.

## Quick start

Once the lessons have been completed (or in a copy of the finished repository):

```bash
make test                          # build and run all tests
make demos                         # build the terminal demos
./build/demos/demo_astar           # run one of them

cd godot/extension/src && godot --headless --dump-gdextension-interface && cd ../../..
make godot                         # build the Godot extension
godot --headless --path godot/project --import
godot --path godot/project         # play the demo scene
```

## Documents

| Document | Content |
|---|---|
| [docs/README.md](docs/README.md) | Index of the lessons |
| [00 — Setting up the environment](docs/00_setup.md) | Tools, Godot, repository layout |
| [01 — Building and testing](docs/01_build_and_tests.md) | The Makefile and the test helpers |
| [02 — 2D vectors](docs/02_vectors.md) | `vec2` |
| [03 — Repeatable random numbers](docs/03_random.md) | `rng` |
| [04 — Finite State Machines](docs/04_fsm.md) | `fsm` and the guard demo |
| [05 — Steering behaviors](docs/05_steering.md) | `steering` |
| [06 — Path finding with A*](docs/06_pathfinding.md) | `grid` and `astar` |
| [07 — Behavior trees](docs/07_behavior_trees.md) | `bt` and the robot demo |
| [08 — Utility AI](docs/08_utility_ai.md) | `utility` and the creature demo |
| [09 — Neural networks from scratch](docs/09_neural_networks.md) | `nn` and XOR |
| [10 — Neuroevolution](docs/10_neuroevolution.md) | `evolve` and the Pong demo |
| [11 — A Godot extension in C](docs/11_godot_extension.md) | The GDExtension bridge |
| [12 — AI nodes in Godot](docs/12_godot_agents.md) | The two nodes and the demo project |

## Repository structure

<details>
<summary>Show the structure (files created during the lessons included)</summary>

```text
Game_AI_C/
├── .vscode/
│   └── c_cpp_properties.json      VS Code include paths
├── core/
│   ├── include/gameai/            public headers of the AI library
│   │   ├── vec2.h  rng.h  fsm.h  steering.h  grid.h  astar.h
│   │   └── bt.h  utility.h  nn.h  evolve.h
│   └── src/                       implementations (one .c per header)
├── tests/
│   ├── test.h                     minimal test helpers
│   └── test_*.c                   one test program per module
├── demos/
│   └── demo_*.c                   terminal demos
├── godot/
│   ├── extension/src/             GDExtension bridge in C
│   │   ├── gd_types.h  gd_api.h  gd_api.c  gd_class.h  gd_class.c
│   │   ├── steering_agent_2d.h/.c  guard_agent_2d.h/.c
│   │   └── gameai_extension.c     entry point
│   └── project/                   Godot demo project
│       ├── project.godot  gameai.gdextension  main.tscn  main.gd
│       └── bin/                   built library (not versioned)
├── docs/                          lessons
├── Makefile
├── LICENSE
├── .editorconfig  .gitattributes  .gitignore
└── README.md
```

</details>

## Design choices

- **C11, no dependencies.** Only the C standard library and the math library.
- **Prefix `gai_`.** Every public name of the library starts with it, to avoid clashes with the code that uses it.
- **Caller-owned memory where possible.** Behavior trees use a fixed array; A* writes into a buffer given by the caller. Modules that allocate (`grid`, `nn`, `evolve`) have a matching `_free` function.
- **Repeatable results.** All randomness comes from `gai_rng` with explicit seeds, so tests and demos give the same output on every run.
- **No third-party files in the repository.** `gdextension_interface.h` is generated from the local Godot installation (lesson 11) and excluded by `.gitignore`.

## Credits and references

- Godot Engine documentation, "GDExtension C example" (CC BY 3.0): reference for the structure of the bridge in lesson 11. The code in this repository is original and targets the Godot 4.7 interface.
- C. W. Reynolds, "Steering Behaviors For Autonomous Characters", Game Developers Conference, 1999 (lesson 05).
- P. E. Hart, N. J. Nilsson and B. Raphael, "A Formal Basis for the Heuristic Determination of Minimum Cost Paths", IEEE Transactions on Systems Science and Cybernetics, 1968 (lesson 06).
- D. Mark, "Behavioral Mathematics for Game AI", Course Technology, 2009 (lesson 08).
- D. E. Rumelhart, G. E. Hinton and R. J. Williams, "Learning representations by back-propagating errors", Nature, 1986 (lesson 09).
- J. H. Holland, "Adaptation in Natural and Artificial Systems", University of Michigan Press, 1975 (lesson 10).
- G. Marsaglia, "Xorshift RNGs", Journal of Statistical Software, 2003 (lesson 03).
- G. E. P. Box and M. E. Muller, "A Note on the Generation of Random Normal Deviates", Annals of Mathematical Statistics, 1958 (lesson 03).

## License

Distributed under the MIT License. See [LICENSE](LICENSE).

---

[↑ Back to top](#top)
