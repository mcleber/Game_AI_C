<a id="top"></a>

# Architecture

[← Back to documentation index](README.md) 

[← Back to README](../README.md)

## Contents

- [Repository layout](#repository-layout)
- [Conventions](#conventions)
- [C23 features in use](#c23-features-in-use)
- [Build system](#build-system)
- [Test framework](#test-framework)

## Repository layout

| Folder | Content |
|---|---|
| `core/include/gameai/` | Public headers of the library (types and function declarations) |
| `core/src/` | Implementation of each header |
| `tests/` | `test.h` and one test program per module |
| `demos/` | Terminal programs that exercise each technique |
| `godot/extension/src/` | GDExtension bridge (the only code that depends on Godot) |
| `godot/project/` | Godot demo project |
| `docs/` | Documentation |

Dependencies flow in one direction: `godot/extension` uses `core`, and `core` uses only the C standard library and the math library. The core can therefore be used with other engines and frameworks.

## Conventions

- **Prefix.** Every public type and function starts with `gai_` (Game AI). C has no namespaces (a language feature that groups names to avoid clashes), so a prefix keeps the library names apart from the names of the program that uses it.
- **Memory ownership.** Modules avoid hidden allocations. The behavior tree stores its nodes in a fixed array; A* writes the path into a buffer supplied by the caller. Modules that allocate (`grid`, `nn`, `evolve`) provide a matching `_free` function, and A* frees its temporary buffers before returning.
- **Repeatability.** All randomness comes from `gai_rng` with an explicit seed. Tests and demos produce the same output on every run.
- **Context pointers.** Callbacks (FSM states, behavior tree leaves, fitness functions) receive a `void *context` supplied by the caller. The library passes it through without reading it, so the game decides what data the callbacks see.
- **Units.** Positions are in pixels, velocities in pixels per second, times in seconds. `dt` ("delta time") is the duration of the current frame.

## C23 features in use

| Feature | Use |
|---|---|
| `bool`, `true`, `false` as keywords | Boolean parameters and results, without `<stdbool.h>` |
| `nullptr` | Null pointer constant with its own type |
| `constexpr` | Typed compile-time constants in source files (for example the A* step costs) |
| `[[maybe_unused]]` | Marks callback parameters that a given implementation does not need |
| `static_assert` without a message | Compile-time checks of the sizes of Godot types in `gd_types.h` |

Constants that appear in public headers and in array sizes of public structs (`GAI_BT_MAX_NODES`, `GAI_NN_MAX_LAYERS`...) remain macros.

## Build system

The `Makefile` builds every `.c` file in `core/src/` into an object file in `build/core/` and packs them into the static library `build/libgameai.a`. Each `tests/test_*.c` and each `demos/*.c` becomes one program linked with that library. File lists come from `$(wildcard ...)`, so new modules need no change to the `Makefile`.

| Command | Effect |
|---|---|
| `make` | Library, tests and demos |
| `make test` | Builds and runs the tests; prints `ALL TESTS PASSED` when all succeed |
| `make demos` | Terminal demos |
| `make godot` | Godot extension `godot/project/bin/libgameai_godot.so` |
| `make clean` | Removes all build output |

Compiler options: `-std=c23` selects the C standard; `-Wall -Wextra -Wpedantic` enable most warnings; `-O2` optimizes; `-g` keeps debug information; `-lm` links the math library. The Godot extension is built with `-fPIC -shared` (position independent code in a shared library) and contains the whole core, so it needs no other file at run time.

## Test framework

`tests/test.h` provides three macros:

| Macro | Behavior |
|---|---|
| `CHECK(condition)` | Counts one check; prints file, line and condition text when it is false |
| `CHECK_NEAR(actual, expected, tolerance)` | Compares numbers with a margin, because floating-point values carry rounding errors |
| `TEST_REPORT(name)` | Prints the totals and returns exit code 0 (all passed) or 1 (failure) from `main` |

`make test` uses the exit code of each program to decide the overall result.

---

[↑ Back to top](#top)

[← Back to documentation index](README.md) 

[← Back to README](../README.md)
