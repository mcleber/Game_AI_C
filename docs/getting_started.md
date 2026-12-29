<a id="top"></a>

# Getting started

[← Back to documentation index](README.md) 

[← Back to README](../README.md)

## Contents

- [Requirements](#requirements)
- [Installing the tools on Ubuntu](#installing-the-tools-on-ubuntu)
- [Building and testing the library](#building-and-testing-the-library)
- [Running the demos](#running-the-demos)
- [Building and running the Godot demo](#building-and-running-the-godot-demo)
- [Known issue: first import in Godot 4.7.2](#known-issue-first-import-in-godot-472)
- [Editor setup](#editor-setup)

## Requirements

| Tool | Version | Purpose |
|---|---|---|
| GCC (GNU C compiler) | 14 or later | C23 support (`-std=c23`) |
| GNU make | any recent | Runs the build rules in the `Makefile` |
| Godot | 4.7 or later, standard build | Godot extension and demo project only |

C23 is the informal name of ISO/IEC 9899:2024, the current edition of the C standard.

## Installing the tools on Ubuntu

`build-essential` installs GCC and `make`; `git` is used to clone the repository.

```bash
sudo apt update
sudo apt install build-essential git unzip
gcc --version
```

The first line printed by `gcc --version` must show version 14 or later.

Godot is distributed as a single executable. The standard (not ".NET") Linux x86_64 build is available at <https://godotengine.org/download/linux>. The commands below install version 4.7.2 into `~/Programs/godot` and create the command `godot` in `~/.local/bin`, a folder that Ubuntu adds to the command search path (`PATH`) once it exists:

```bash
mkdir -p ~/Programs/godot
unzip ~/Downloads/Godot_v4.7.2-stable_linux.x86_64.zip -d ~/Programs/godot
chmod +x ~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64
mkdir -p ~/.local/bin
ln -s ~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64 ~/.local/bin/godot
godot --version
```

## Building and testing the library

```bash
make test
```

This compiles the library into `build/libgameai.a`, builds one test program per module and runs them. Expected result (compiler command lines omitted):

```text
astar            17 checks, 0 failed
bt               20 checks, 0 failed
evolve           6 checks, 0 failed
fsm              9 checks, 0 failed
nn               9 checks, 0 failed
rng              5 checks, 0 failed
steering         11 checks, 0 failed
utility          12 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Each line shows the module name, the number of checks performed and the number of checks that failed. `ALL TESTS PASSED` is printed only when every test program succeeds.

## Running the demos

```bash
make demos
./build/demos/demo_fsm
./build/demos/demo_steering
./build/demos/demo_astar
./build/demos/demo_bt
./build/demos/demo_utility
./build/demos/demo_pong_evolve
```

The output of each demo and how to read it are described in the document of the corresponding module.

## Building and running the Godot demo

1. Generate the GDExtension interface header from the installed Godot. The header belongs to Godot (MIT license) and is not stored in the repository:

```bash
cd godot/extension/src
godot --headless --dump-gdextension-interface
cd ../../..
```

2. Build the extension, import the project once and run it:

```bash
make godot
godot --headless --path godot/project --import
godot --path godot/project
```

`--headless` runs Godot without a window. The import step registers the extension in the project cache (`godot/project/.godot/`); without it, Godot does not know the C classes and the scene fails to load. The scene is described in [Godot nodes](godot_nodes.md).

3. Optional automatic check, without a window:

```bash
godot --headless --fixed-fps 60 --path godot/project -- --selftest
```

The last line of the output must be `SELFTEST PASSED`.

## Known issue: first import in Godot 4.7.2

In the tests performed for this project with Godot 4.7.2, the first import of a project that contains a GDExtension registering classes ends with `Aborted` (exit code 134) after the import has finished. The same behavior was reproduced with a minimal class registered as in the official Godot "GDExtension C example", so it is not specific to this code. The project cache is complete after that run, and every later run works normally. Closing the editor after the first time it opens the project may likewise end with a crash.

## Editor setup

`.vscode/c_cpp_properties.json` configures the include paths (`core/include`, `tests`, `godot/extension/src`) and the C23 standard for the Visual Studio Code C/C++ extension.

---

[↑ Back to top](#top)

[← Back to documentation index](README.md) 

[← Back to main README](../README.md)
