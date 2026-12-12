# Lesson 01 — Building and testing

## Contents

- [Goal](#goal)
- [How the Makefile works](#how-the-makefile-works)
- [Step 1: Create the test helpers](#step-1-create-the-test-helpers)
- [How every module will be built](#how-every-module-will-be-built)
- [Summary](#summary)

## Goal

Understand the `Makefile` that builds the project and write `tests/test.h`, the tiny test framework used by every later lesson.

## How the Makefile works

The `Makefile` is already in the repository root. It is not typed in the lessons because it does not contain AI code, but it is worth reading once:

```makefile
# Makefile - builds the Game AI library, its tests, demos and the Godot extension.
#
#   make            build the library, tests and demos
#   make test       build and run all tests
#   make demos      build the terminal demos
#   make godot      build the Godot extension (needs godot/extension/src/gdextension_interface.h)
#   make clean      remove everything that was built

CC      := gcc
CFLAGS  := -std=c11 -Wall -Wextra -Wpedantic -O2 -g -Icore/include
LDLIBS  := -lm

BUILD   := build
CORE_SRC  := $(wildcard core/src/*.c)
CORE_OBJ  := $(patsubst core/src/%.c,$(BUILD)/core/%.o,$(CORE_SRC))
LIB       := $(BUILD)/libgameai.a

TEST_SRC  := $(wildcard tests/test_*.c)
TEST_BIN  := $(patsubst tests/%.c,$(BUILD)/tests/%,$(TEST_SRC))

DEMO_SRC  := $(wildcard demos/*.c)
DEMO_BIN  := $(patsubst demos/%.c,$(BUILD)/demos/%,$(DEMO_SRC))

# The Godot extension is a shared library (.so). Its code and the core code
# are compiled again with -fPIC (position independent code), which shared
# libraries require. -Wno-cast-function-type silences a warning about
# casting the generic function pointer returned by Godot's
# get_proc_address to each specific function type, which is the intended use.
EXT_SRC   := $(wildcard godot/extension/src/*.c)
EXT_LIB   := godot/project/bin/libgameai_godot.so

.PHONY: all test demos godot clean

all: $(LIB) $(TEST_BIN) $(DEMO_BIN)

$(BUILD)/core/%.o: core/src/%.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

$(LIB): $(CORE_OBJ)
	ar rcs $@ $^

$(BUILD)/tests/%: tests/%.c $(LIB)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -Itests $< $(LIB) $(LDLIBS) -o $@

$(BUILD)/demos/%: demos/%.c $(LIB)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) $< $(LIB) $(LDLIBS) -o $@

test: $(TEST_BIN)
	@failed=0; for t in $(TEST_BIN); do ./$$t || failed=1; done; \
	if [ $$failed -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "SOME TESTS FAILED"; exit 1; fi

demos: $(DEMO_BIN)

godot: $(EXT_LIB)

$(EXT_LIB): $(EXT_SRC) $(CORE_SRC)
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -Wno-cast-function-type -fPIC -shared -Igodot/extension/src $(EXT_SRC) $(CORE_SRC) $(LDLIBS) -o $@

clean:
	rm -rf $(BUILD) $(EXT_LIB)
```

Main points:

- `CFLAGS` are the compiler options. `-std=c11` selects the C standard; `-Wall -Wextra -Wpedantic` turn on most warnings (messages about code that compiles but is probably wrong); `-O2` optimizes; `-g` keeps debug information for a debugger such as GDB; `-Icore/include` adds the folder of the headers to the include search path.
- `LDLIBS := -lm` links the math library (`sqrtf`, `tanhf`...). On Linux it is a separate library and must be named explicitly.
- `$(wildcard core/src/*.c)` lists every `.c` file in the folder. New modules are picked up automatically: there is no list of files to keep up to date.
- Every `.c` file of the core becomes an object file (`.o`, compiled code that is not yet a program) in `build/core/`. `ar rcs` packs all of them into `build/libgameai.a`, a static library (an archive of object files that is copied into each program that uses it).
- Each `tests/test_*.c` and each `demos/*.c` becomes one program, linked with that library.
- `make test` runs every test program and prints `ALL TESTS PASSED` only if all of them succeed.

Commands used in the course:

| Command | Effect |
|---|---|
| `make` | Builds the library, tests and demos. |
| `make test` | Builds and runs the tests. |
| `make godot` | Builds the Godot extension (lessons 11 and 12). |
| `make clean` | Deletes everything that was built. |

## Step 1: Create the test helpers

A test is a small program that calls library functions with known inputs and checks the results. Testing every module right after writing it finds mistakes while the code is still fresh in memory.

Create `tests/test.h`:

```c
/*
 * test.h - Minimal test helpers. Each test program includes this file,
 * calls CHECK / CHECK_NEAR, and ends main() with TEST_REPORT().
 */
#ifndef GAMEAI_TEST_H
#define GAMEAI_TEST_H

#include <math.h>
#include <stdio.h>

static int tests_run = 0;
static int tests_failed = 0;

#define CHECK(condition)                                                   \
    do {                                                                   \
        tests_run++;                                                       \
        if (!(condition)) {                                                \
            tests_failed++;                                                \
            printf("  FAIL %s:%d: %s\n", __FILE__, __LINE__, #condition);  \
        }                                                                  \
    } while (0)

#define CHECK_NEAR(actual, expected, tolerance)                            \
    do {                                                                   \
        tests_run++;                                                       \
        double a_ = (double)(actual);                                      \
        double e_ = (double)(expected);                                    \
        if (fabs(a_ - e_) > (double)(tolerance)) {                         \
            tests_failed++;                                                \
            printf("  FAIL %s:%d: %s = %g, expected %g\n",                 \
                   __FILE__, __LINE__, #actual, a_, e_);                   \
        }                                                                  \
    } while (0)

#define TEST_REPORT(name)                                                  \
    do {                                                                   \
        printf("%-16s %d checks, %d failed\n", name, tests_run,            \
               tests_failed);                                              \
        return tests_failed == 0 ? 0 : 1;                                  \
    } while (0)

#endif /* GAMEAI_TEST_H */
```

How it works:

- `CHECK(condition)` counts one check and prints the file, line and the condition text when it is false. `#condition` is the preprocessor "stringizing" operator: it turns the code of the argument into a string, so the message shows exactly what failed.
- `CHECK_NEAR(actual, expected, tolerance)` compares numbers with a margin. Floating-point numbers (`float`, `double`) are stored with limited precision, so `0.1f * 3` is not exactly `0.3f`; comparing them with `==` would fail for no real reason.
- `do { ... } while (0)` wraps the macro so that it behaves like one single statement, even inside an `if` without braces.
- `TEST_REPORT(name)` prints the totals and returns 0 (success) or 1 (failure) from `main`. `make test` uses that return value, called the exit code, to decide whether everything passed.
- The counters are `static`: each test program has its own copy.

## How every module will be built

Lessons 02 to 10 follow the same order:

1. The header (`core/include/gameai/<module>.h`): types and function declarations, with comments that explain the idea.
2. The implementation (`core/src/<module>.c`).
3. The test (`tests/test_<module>.c`).
4. When useful, a demo (`demos/demo_<module>.c`).
5. `make test` (and the demo) at the end.

## Summary

The build is driven by `make`, and every module will have its own test program based on `tests/test.h`. The next lesson writes the first module: 2D vectors.
