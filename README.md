<a id="top"></a>

# Game AI in C

![Platform](https://img.shields.io/badge/Platform-Ubuntu%2026.04-E95420?logo=ubuntu&logoColor=white)
![Engine](https://img.shields.io/badge/Engine-Godot%204.7-478CBF?logo=godotengine&logoColor=white)
![IDE](https://img.shields.io/badge/IDE-VS%20Code-007ACC?logo=visualstudiocode&logoColor=white)
![Language](https://img.shields.io/badge/Language-C23-A8B9CC?logo=c&logoColor=white)
![Compiler](https://img.shields.io/badge/Compiler-GCC%2014%2B-555555?logo=gnu&logoColor=white)
![Build](https://img.shields.io/badge/Build-Make-6D00CC)
![License](https://img.shields.io/badge/License-MIT-green)

A library of artificial intelligence techniques for games, written in C23 with no external dependencies, and a GDExtension that runs it inside the Godot engine.

## Contents

- [Overview](#overview)
- [Requirements](#requirements)
- [Build](#build)
- [Documents](#documents)
- [Repository structure](#repository-structure)
- [License](#license)

## Overview

The library covers the classic families of game AI: decision making (finite state machine, behavior tree, utility AI), movement (steering behaviors), navigation (A* path finding) and learning (neural network and neuroevolution). Each module has its implementation, a test program and a design document in `docs/`.

## Requirements

- GCC 14 or later (C23 support) and GNU make.
- Godot 4.8 or later, standard build, for the Godot extension only.

## Build

| Command | Effect |
|---|---|
| `make` | Builds the library, tests and demos |
| `make test` | Builds and runs all tests |
| `make demos` | Builds the terminal demos |
| `make godot` | Builds the Godot extension |
| `make clean` | Removes all build output |

The `Makefile` finds new source files automatically: files added to `core/src/`, `tests/` and `demos/` are built without changes to it.

## Documents

| Document | Content |
|---|---|
| [Documentation index](docs/README.md) | List of all documents |
| [Getting started](docs/getting_started.md) | Requirements, build, tests, demos, Godot demo |
| [Architecture](docs/architecture.md) | Layout, conventions, C23 features, build system, tests |
| [Vectors](docs/vec2.md) | `vec2` |
| [Random numbers](docs/rng.md) | `rng` |
| [Finite state machine](docs/fsm.md) | `fsm` |
| [Steering behaviors](docs/steering.md) | `steering` |
| [Path finding](docs/pathfinding.md) | `grid`, `astar` |
| [Behavior tree](docs/behavior_tree.md) | `bt` |
| [Utility AI](docs/utility_ai.md) | `utility` |
| [Neural network](docs/neural_network.md) | `nn` |
| [Neuroevolution](docs/neuroevolution.md) | `evolve` and the Pong demo |
| [GDExtension bridge](docs/godot_extension.md) | How the library is exposed to Godot |
| [Godot nodes](docs/godot_nodes.md) | Node reference and demo project |

## Repository structure

<details>
<summary>Show the structure</summary>

```text
Game_AI_C/
├── core/
│   ├── include/gameai/            public headers
│   └── src/                       implementations
├── tests/                         test programs
├── demos/                         terminal demos
├── godot/
│   ├── extension/src/             GDExtension bridge
│   └── project/                   Godot demo project
├── docs/                          documentation
├── Makefile
├── .editorconfig
├── .gitattributes
├── .gitignore
├── LICENSE
└── README.md
```

</details>

## License

Distributed under the MIT License. See [LICENSE](LICENSE).

## References

- C. W. Reynolds, "Steering Behaviors For Autonomous Characters", Proceedings of the Game Developers Conference, 1999.
- P. E. Hart, N. J. Nilsson and B. Raphael, "A Formal Basis for the Heuristic Determination of Minimum Cost Paths", IEEE Transactions on Systems Science and Cybernetics, vol. 4, no. 2, pp. 100–107, 1968. DOI 10.1109/TSSC.1968.300136.
- D. Mark, "Behavioral Mathematics for Game AI", Charles River Media (Course Technology, Cengage Learning), 2009.
- D. E. Rumelhart, G. E. Hinton and R. J. Williams, "Learning representations by back-propagating errors", Nature, vol. 323, pp. 533–536, 1986. DOI 10.1038/323533a0.
- J. H. Holland, "Adaptation in Natural and Artificial Systems", University of Michigan Press, Ann Arbor, 1975.
- G. Marsaglia, "Xorshift RNGs", Journal of Statistical Software, vol. 8, no. 14, 2003. DOI 10.18637/jss.v008.i14.
- G. E. P. Box and M. E. Muller, "A Note on the Generation of Random Normal Deviates", The Annals of Mathematical Statistics, vol. 29, no. 2, pp. 610–611, 1958. DOI 10.1214/aoms/1177706645.
- Godot Engine documentation, "GDExtension C example" (CC BY 3.0): reference for the structure of the GDExtension bridge. The code in this repository is original and targets the Godot 4.7 interface.

---

[↑ Back to top](#top)
