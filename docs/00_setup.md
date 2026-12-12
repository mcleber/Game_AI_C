# Lesson 00 — Setting up the environment

## Contents

- [Goal](#goal)
- [Step 1: Install the C tools](#step-1-install-the-c-tools)
- [Step 2: Install Godot 4.7](#step-2-install-godot-47)
- [Step 3: Get the repository](#step-3-get-the-repository)
- [Step 4: Open the repository in VS Code](#step-4-open-the-repository-in-vs-code)
- [How the repository is organized](#how-the-repository-is-organized)
- [Summary](#summary)

## Goal

Prepare an Ubuntu machine with everything the course uses: a C compiler, the `make` build tool, `git`, the Godot engine and an editor.

## Step 1: Install the C tools

`build-essential` installs GCC (the GNU C compiler) and `make` (a program that runs build commands described in a file called `Makefile`). `git` is the version control tool used to publish the repository on GitHub. `unzip` extracts the Godot download.

```bash
sudo apt update
sudo apt install build-essential git unzip
```

## Step 2: Install Godot 4.7

The course targets Godot 4.7, the stable version at the time of writing (4.7.2). The C extension uses interface functions that exist only from Godot 4.7 on, so older versions will not load it.

1. Download the **standard** (not ".NET") Linux x86_64 build from <https://godotengine.org/download/linux>. The file is called `Godot_v4.7.2-stable_linux.x86_64.zip`. The ".NET" build adds C# support, which is not used here.
2. Extract it into a folder of programs and create a short command name, `godot`, pointing to it. `~/.local/bin` is a folder that Ubuntu adds to the command search path (`PATH`) automatically once it exists.

```bash
mkdir -p ~/Programs/godot
unzip ~/Downloads/Godot_v4.7.2-stable_linux.x86_64.zip -d ~/Programs/godot
chmod +x ~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64
mkdir -p ~/.local/bin
ln -s ~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64 ~/.local/bin/godot
```

3. Close the terminal, open a new one and check:

```bash
godot --version
```

The expected output starts with `4.7.2.stable`.

## Step 3: Get the repository

Clone (download with its history) the repository into the Desktop:

```bash
cd ~/Desktop
git clone https://github.com/<your-user>/Game_AI_C.git
cd Game_AI_C
```

Replace `<your-user>` with the GitHub account that holds the repository. When the course files were received as a `.zip` instead, extract it into `~/Desktop/Game_AI_C`.

## Step 4: Open the repository in VS Code

```bash
code .
```

The file `.vscode/c_cpp_properties.json` tells the VS Code C extension where the headers of the course are (`core/include` and `godot/extension/src`), so that it does not mark `#include "gameai/vec2.h"` as an error.

## How the repository is organized

| Folder | Content |
|---|---|
| `core/include/gameai/` | Headers (`.h` files) of the AI library: the public interface, meaning the types and functions other code may use. |
| `core/src/` | Implementations (`.c` files) of the library. |
| `tests/` | One test program per module. `make test` builds and runs them all. |
| `demos/` | Small terminal programs that show each technique working. |
| `godot/extension/src/` | The bridge between the C library and Godot (a GDExtension). |
| `godot/project/` | A Godot project that uses the C nodes. |
| `docs/` | These lessons. |

All AI code is plain C11 (the 2011 version of the C standard) with no external libraries. Only the files in `godot/extension/src/` know that Godot exists, so the core library can also be used with SFML, SDL or any other engine.

Every function and type of the library starts with the prefix `gai_` (Game AI). C has no namespaces (a way of grouping names to avoid clashes), so a prefix is the usual way to keep the names of a library apart from the names of the program that uses it.

## Summary

The machine now has GCC, `make`, `git` and Godot 4.7, and the repository is open in VS Code. The next lesson explains how the project is built and tested.
