# Lesson 06 — Path finding with A*

## Contents

- [Goal](#goal)
- [Concepts](#concepts)
- [Step 1: The grid header](#step-1-the-grid-header)
- [Step 2: The grid implementation](#step-2-the-grid-implementation)
- [Step 3: The A* header](#step-3-the-a-header)
- [Step 4: The A* implementation](#step-4-the-a-implementation)
- [Step 5: The test](#step-5-the-test)
- [Step 6: The demo](#step-6-the-demo)
- [Step 7: Build and run](#step-7-build-and-run)
- [Summary](#summary)

## Goal

Find the shortest path between two cells of a tile map, avoiding walls, with the A* ("A-star") algorithm (P. E. Hart, N. J. Nilsson and B. Raphael, 1968).

## Concepts

**The map.** The level is a grid of cells; each cell is free or a wall. A path is a list of neighboring free cells from the start to the goal. With 4 directions a step goes up, down, left or right and costs 1. With 8 directions diagonal steps are allowed and cost √2 ≈ 1.414 (the diagonal of a unit square).

**The idea of A\*.** For every cell the algorithm tracks:

- `g`: the cost of the best path found so far from the start to that cell;
- `h`: the **heuristic**, an estimate of the cost from the cell to the goal;
- `f = g + h`: the estimated total cost of a path through that cell.

It keeps an **open list** of cells to examine and always takes the one with the lowest `f`. When it takes a cell (marking it **closed**, meaning finished), it looks at the neighbors: if going through the current cell gives a neighbor a lower `g`, the neighbor's `g` and its **parent** (the cell it was reached from) are updated, and the neighbor goes into the open list. When the goal is taken, the path is rebuilt by following the parents back to the start.

The heuristic must never overestimate the real cost (such a heuristic is called **admissible**); then A* always returns a shortest path. The course uses:

- Manhattan distance `|dx| + |dy|` for 4 directions (the distance walking along city blocks);
- octile distance `diagonal * 1.414 + straight * 1` for 8 directions, where `diagonal = min(|dx|, |dy|)` and `straight = max(|dx|, |dy|) - diagonal`.

**The open list as a binary heap.** Finding the lowest `f` by scanning a plain array costs time proportional to its size every time. A **binary heap** is an array arranged as a tree in which every parent is smaller than its children (the children of position `i` are at `2i+1` and `2i+2`). The smallest item is always at position 0, and adding or removing one item only takes a number of swaps proportional to log₂ of the size.

When a cell's `g` improves while it is already in the heap, the course simply pushes it again. The old copy is skipped later because the cell is already closed when it comes out. This is called **lazy deletion**; it is simpler than updating the item in place.

**Corner cutting.** A diagonal step between two walls that touch at a corner would pass "through" the wall. The implementation forbids a diagonal step when either of the two straight cells next to it is a wall.

## Step 1: The grid header

Create `core/include/gameai/grid.h`:

```c
/*
 * grid.h - Tile map used by path finding.
 *
 * The map is a rectangle of w x h cells. Each cell is either free (0)
 * or a wall (1). Cell (0, 0) is the top-left corner; x grows to the
 * right and y grows downward, as in Godot.
 */
#ifndef GAMEAI_GRID_H
#define GAMEAI_GRID_H

typedef struct {
    int x;
    int y;
} gai_cell;

typedef struct {
    int            width;
    int            height;
    unsigned char *cells; /* width * height bytes, row by row */
} gai_grid;

/* Allocates an all-free grid. Returns 0 on success, -1 on failure. */
int  gai_grid_init(gai_grid *grid, int width, int height);
void gai_grid_free(gai_grid *grid);

/* Fills a grid from text: '#' is a wall, any other character is free.
 * Each string in rows is one row; all rows must have the same length. */
int  gai_grid_from_text(gai_grid *grid, const char *const *rows, int row_count);

int  gai_grid_in_bounds(const gai_grid *grid, int x, int y);
int  gai_grid_is_free(const gai_grid *grid, int x, int y);
void gai_grid_set_wall(gai_grid *grid, int x, int y, int is_wall);

#endif /* GAMEAI_GRID_H */
```

## Step 2: The grid implementation

Create `core/src/grid.c`:

```c
/*
 * grid.c - Tile map implementation.
 */
#include <stdlib.h>
#include <string.h>

#include "gameai/grid.h"

int gai_grid_init(gai_grid *grid, int width, int height)
{
    grid->width = 0;
    grid->height = 0;
    grid->cells = NULL;
    if (width <= 0 || height <= 0) {
        return -1;
    }
    grid->cells = calloc((size_t)width * (size_t)height, 1); /* all zero = free */
    if (grid->cells == NULL) {
        return -1;
    }
    grid->width = width;
    grid->height = height;
    return 0;
}

void gai_grid_free(gai_grid *grid)
{
    free(grid->cells);
    grid->cells = NULL;
    grid->width = 0;
    grid->height = 0;
}

int gai_grid_from_text(gai_grid *grid, const char *const *rows, int row_count)
{
    if (row_count <= 0) {
        return -1;
    }
    int width = (int)strlen(rows[0]);
    if (gai_grid_init(grid, width, row_count) != 0) {
        return -1;
    }
    for (int y = 0; y < row_count; y++) {
        if ((int)strlen(rows[y]) != width) {
            gai_grid_free(grid);
            return -1;
        }
        for (int x = 0; x < width; x++) {
            gai_grid_set_wall(grid, x, y, rows[y][x] == '#');
        }
    }
    return 0;
}

int gai_grid_in_bounds(const gai_grid *grid, int x, int y)
{
    return x >= 0 && y >= 0 && x < grid->width && y < grid->height;
}

int gai_grid_is_free(const gai_grid *grid, int x, int y)
{
    return gai_grid_in_bounds(grid, x, y) && grid->cells[y * grid->width + x] == 0;
}

void gai_grid_set_wall(gai_grid *grid, int x, int y, int is_wall)
{
    if (gai_grid_in_bounds(grid, x, y)) {
        grid->cells[y * grid->width + x] = is_wall ? 1 : 0;
    }
}
```

The cells are stored in one array, row after row; cell `(x, y)` is at index `y * width + x`. `calloc` allocates memory filled with zeros, so a new grid is all free.

## Step 3: The A* header

Create `core/include/gameai/astar.h`:

```c
/*
 * astar.h - A* ("A-star") path finding on a gai_grid.
 *
 * Algorithm from P. E. Hart, N. J. Nilsson and B. Raphael,
 * "A Formal Basis for the Heuristic Determination of Minimum Cost Paths",
 * IEEE Transactions on Systems Science and Cybernetics, 1968.
 */
#ifndef GAMEAI_ASTAR_H
#define GAMEAI_ASTAR_H

#include "gameai/grid.h"

#define GAI_ASTAR_NO_PATH      (-1) /* goal cannot be reached           */
#define GAI_ASTAR_BAD_INPUT    (-2) /* start or goal is a wall/outside  */
#define GAI_ASTAR_BUFFER_SMALL (-3) /* path longer than max_path_len    */
#define GAI_ASTAR_NO_MEMORY    (-4)

/*
 * Finds the cheapest path from start to goal.
 *   allow_diagonal: 0 = 4 directions, 1 = 8 directions (no corner cutting).
 *   out_path:       receives the cells, start first and goal last.
 * Returns the number of cells written, or one of the negative codes above.
 * If nodes_expanded is not NULL it receives how many cells were examined,
 * a measure of how much work the search did.
 */
int gai_astar_find(const gai_grid *grid, gai_cell start, gai_cell goal,
                   int allow_diagonal, gai_cell *out_path, int max_path_len,
                   int *nodes_expanded);

#endif /* GAMEAI_ASTAR_H */
```

The caller provides the output buffer (`out_path` and its size). The library does not decide how the game stores paths, and the caller frees nothing.

## Step 4: The A* implementation

Create `core/src/astar.c`:

```c
/*
 * astar.c - A* path finding implementation.
 *
 * Data per cell (index = y * width + x):
 *   g      - cost of the best known path from start to this cell;
 *   parent - previous cell on that path (-1 = none);
 *   closed - 1 when the cell is finished and will not change again.
 * The "open list" (cells waiting to be examined) is a binary heap ordered
 * by f = g + h, where h is the heuristic: an estimate of the remaining
 * cost that never overestimates it.
 */
#include <math.h>
#include <stdlib.h>

#include "gameai/astar.h"

#define COST_STRAIGHT 1.0f
#define COST_DIAGONAL 1.41421356f

typedef struct {
    float f;
    int   index;
} heap_item;

typedef struct {
    heap_item *items;
    int        size;
} heap;

/* Adds an item and moves it up until its parent has a smaller f. */
static void heap_push(heap *h, float f, int index)
{
    int i = h->size++;
    h->items[i].f = f;
    h->items[i].index = index;
    while (i > 0) {
        int parent = (i - 1) / 2;
        if (h->items[parent].f <= h->items[i].f) {
            break;
        }
        heap_item tmp = h->items[parent];
        h->items[parent] = h->items[i];
        h->items[i] = tmp;
        i = parent;
    }
}

/* Removes the item with the smallest f (the root). */
static heap_item heap_pop(heap *h)
{
    heap_item top = h->items[0];
    h->items[0] = h->items[--h->size];
    int i = 0;
    for (;;) {
        int left = 2 * i + 1;
        int right = left + 1;
        int smallest = i;
        if (left < h->size && h->items[left].f < h->items[smallest].f) {
            smallest = left;
        }
        if (right < h->size && h->items[right].f < h->items[smallest].f) {
            smallest = right;
        }
        if (smallest == i) {
            break;
        }
        heap_item tmp = h->items[smallest];
        h->items[smallest] = h->items[i];
        h->items[i] = tmp;
        i = smallest;
    }
    return top;
}

static float heuristic(int x, int y, gai_cell goal, int allow_diagonal)
{
    float dx = fabsf((float)(x - goal.x));
    float dy = fabsf((float)(y - goal.y));
    if (!allow_diagonal) {
        return dx + dy; /* Manhattan distance */
    }
    /* Octile distance: diagonal steps first, then straight steps. */
    float diag = fminf(dx, dy);
    float straight = fmaxf(dx, dy) - diag;
    return diag * COST_DIAGONAL + straight * COST_STRAIGHT;
}

int gai_astar_find(const gai_grid *grid, gai_cell start, gai_cell goal,
                   int allow_diagonal, gai_cell *out_path, int max_path_len,
                   int *nodes_expanded)
{
    static const int dx[8] = { 1, -1, 0, 0, 1, 1, -1, -1 };
    static const int dy[8] = { 0, 0, 1, -1, 1, -1, 1, -1 };
    int directions = allow_diagonal ? 8 : 4;
    int n = grid->width * grid->height;
    int result = GAI_ASTAR_NO_PATH;
    int expanded = 0;

    if (!gai_grid_is_free(grid, start.x, start.y) ||
        !gai_grid_is_free(grid, goal.x, goal.y)) {
        return GAI_ASTAR_BAD_INPUT;
    }

    float         *g = malloc(sizeof(float) * (size_t)n);
    int           *parent = malloc(sizeof(int) * (size_t)n);
    unsigned char *closed = calloc((size_t)n, 1);
    heap           open = { malloc(sizeof(heap_item) * (size_t)(n * directions + 1)), 0 };

    if (g == NULL || parent == NULL || closed == NULL || open.items == NULL) {
        result = GAI_ASTAR_NO_MEMORY;
        goto cleanup;
    }
    for (int i = 0; i < n; i++) {
        g[i] = INFINITY;
        parent[i] = -1;
    }

    int start_index = start.y * grid->width + start.x;
    int goal_index = goal.y * grid->width + goal.x;
    g[start_index] = 0.0f;
    heap_push(&open, heuristic(start.x, start.y, goal, allow_diagonal), start_index);

    while (open.size > 0) {
        heap_item item = heap_pop(&open);
        int current = item.index;
        if (closed[current]) {
            continue; /* an older, worse copy of a cell already finished */
        }
        closed[current] = 1;
        expanded++;

        if (current == goal_index) {
            result = 0; /* found; the path is rebuilt below */
            break;
        }

        int cx = current % grid->width;
        int cy = current / grid->width;
        for (int d = 0; d < directions; d++) {
            int nx = cx + dx[d];
            int ny = cy + dy[d];
            if (!gai_grid_is_free(grid, nx, ny)) {
                continue;
            }
            int diagonal = (dx[d] != 0 && dy[d] != 0);
            if (diagonal && (!gai_grid_is_free(grid, cx + dx[d], cy) ||
                             !gai_grid_is_free(grid, cx, cy + dy[d]))) {
                continue; /* do not cut through the corner of a wall */
            }
            int neighbor = ny * grid->width + nx;
            if (closed[neighbor]) {
                continue;
            }
            float new_g = g[current] + (diagonal ? COST_DIAGONAL : COST_STRAIGHT);
            if (new_g < g[neighbor]) {
                g[neighbor] = new_g;
                parent[neighbor] = current;
                heap_push(&open, new_g + heuristic(nx, ny, goal, allow_diagonal), neighbor);
            }
        }
    }

    if (result == 0) {
        /* Count the cells by walking the parents back from the goal. */
        int length = 0;
        for (int i = goal_index; i != -1; i = parent[i]) {
            length++;
        }
        if (length > max_path_len) {
            result = GAI_ASTAR_BUFFER_SMALL;
        } else {
            /* Write from the end so that start ends up first. */
            int k = length - 1;
            for (int i = goal_index; i != -1; i = parent[i]) {
                out_path[k].x = i % grid->width;
                out_path[k].y = i / grid->width;
                k--;
            }
            result = length;
        }
    }

cleanup:
    if (nodes_expanded != NULL) {
        *nodes_expanded = expanded;
    }
    free(g);
    free(parent);
    free(closed);
    free(open.items);
    return result;
}
```

Points to notice:

- `INFINITY` (from `math.h`) is the initial `g` of every cell: "no path known yet".
- The heap array has room for `n * directions + 1` items: each cell can be pushed at most once per neighbor that improves it, which bounds the number of pushes.
- `goto cleanup` jumps to the end of the function, where all memory is freed. It is a common C pattern for a function with several exits that must release the same resources.
- The path is counted first and then written from the end, so that the start ends up in `out_path[0]` without reversing an array.

## Step 5: The test

Create `tests/test_astar.c`:

```c
/*
 * test_astar.c - Tests for the grid and A* path finding.
 */
#include <stdlib.h>

#include "gameai/astar.h"
#include "test.h"

int main(void)
{
    static const char *const map[] = {
        "..........",
        ".########.",
        ".#......#.",
        ".#.####.#.",
        "...#..#...",
        "####..####",
    };
    gai_grid grid;
    CHECK(gai_grid_from_text(&grid, map, 6) == 0);
    CHECK(grid.width == 10 && grid.height == 6);
    CHECK(!gai_grid_is_free(&grid, 1, 1));
    CHECK(gai_grid_is_free(&grid, 0, 0));
    CHECK(!gai_grid_is_free(&grid, -1, 0));

    gai_cell path[64];
    int expanded = 0;

    /* Straight line along the top row: 10 cells. */
    int n = gai_astar_find(&grid, (gai_cell){0, 0}, (gai_cell){9, 0}, 0, path, 64, &expanded);
    CHECK(n == 10);
    CHECK(path[0].x == 0 && path[0].y == 0);
    CHECK(path[n - 1].x == 9 && path[n - 1].y == 0);

    /* Every step moves to a neighbor cell that is free. */
    n = gai_astar_find(&grid, (gai_cell){0, 4}, (gai_cell){9, 4}, 0, path, 64, &expanded);
    CHECK(n > 0);
    int valid = 1;
    for (int i = 1; i < n; i++) {
        int step = abs(path[i].x - path[i - 1].x) + abs(path[i].y - path[i - 1].y);
        if (step != 1 || !gai_grid_is_free(&grid, path[i].x, path[i].y)) {
            valid = 0;
        }
    }
    CHECK(valid);
    /* Shortest route goes through the box: 13 steps, so 14 cells. */
    CHECK(n == 14);

    /* The pocket around (4,4) is closed on every side. */
    n = gai_astar_find(&grid, (gai_cell){0, 0}, (gai_cell){4, 4}, 0, path, 64, &expanded);
    CHECK(n == GAI_ASTAR_NO_PATH);

    /* Walls and outside cells are rejected. */
    CHECK(gai_astar_find(&grid, (gai_cell){1, 1}, (gai_cell){0, 0}, 0, path, 64, NULL) == GAI_ASTAR_BAD_INPUT);

    /* A buffer that is too small is reported. */
    CHECK(gai_astar_find(&grid, (gai_cell){0, 0}, (gai_cell){9, 0}, 0, path, 5, NULL) == GAI_ASTAR_BUFFER_SMALL);

    /* With diagonals on an open grid the path is shorter. */
    gai_grid open_grid;
    gai_grid_init(&open_grid, 8, 8);
    int straight = gai_astar_find(&open_grid, (gai_cell){0, 0}, (gai_cell){7, 7}, 0, path, 64, NULL);
    int diagonal = gai_astar_find(&open_grid, (gai_cell){0, 0}, (gai_cell){7, 7}, 1, path, 64, NULL);
    CHECK(straight == 15);
    CHECK(diagonal == 8);

    /* No corner cutting: a diagonal step past a wall corner is refused. */
    gai_grid_set_wall(&open_grid, 1, 0, 1);
    gai_grid_set_wall(&open_grid, 0, 1, 1);
    CHECK(gai_astar_find(&open_grid, (gai_cell){0, 0}, (gai_cell){1, 1}, 1, path, 64, NULL) == GAI_ASTAR_NO_PATH);

    gai_grid_free(&open_grid);
    gai_grid_free(&grid);
    TEST_REPORT("astar");
}
```

`(gai_cell){0, 0}` is a **compound literal**: a temporary struct value written inline.

## Step 6: The demo

Create `demos/demo_astar.c`:

```c
/*
 * demo_astar.c - Finds paths on a text map and prints them.
 *
 * '#' is a wall, '.' is free, 'S' is the start, 'G' the goal and '*'
 * marks the path. The same map is solved with 4 and with 8 directions.
 */
#include <stdio.h>
#include <string.h>

#include "gameai/astar.h"

#define MAX_PATH 256

static const char *const map[] = {
    "..............................",
    "..######################......",
    "........................#.....",
    "..............#.........#.....",
    "######........#.........#.....",
    ".....#........#.....#####.....",
    ".....#........#...............",
    ".....##########...............",
    "..............................",
    "..........#########...........",
};
#define ROWS ((int)(sizeof(map) / sizeof(map[0])))

static void solve(const gai_grid *grid, gai_cell start, gai_cell goal, int diagonal)
{
    gai_cell path[MAX_PATH];
    int expanded = 0;
    int n = gai_astar_find(grid, start, goal, diagonal, path, MAX_PATH, &expanded);

    printf("\n%s directions: ", diagonal ? "8" : "4");
    if (n < 0) {
        printf("no path (code %d)\n", n);
        return;
    }
    printf("%d cells, %d cells examined\n", n, expanded);

    char rows[ROWS][64];
    for (int y = 0; y < ROWS; y++) {
        strcpy(rows[y], map[y]);
    }
    for (int i = 0; i < n; i++) {
        rows[path[i].y][path[i].x] = '*';
    }
    rows[start.y][start.x] = 'S';
    rows[goal.y][goal.x] = 'G';
    for (int y = 0; y < ROWS; y++) {
        printf("  %s\n", rows[y]);
    }
}

int main(void)
{
    gai_grid grid;
    if (gai_grid_from_text(&grid, map, ROWS) != 0) {
        printf("invalid map\n");
        return 1;
    }
    gai_cell start = { 1, 6 };
    gai_cell goal = { 27, 3 };
    solve(&grid, start, goal, 0);
    solve(&grid, start, goal, 1);
    gai_grid_free(&grid);
    return 0;
}
```

## Step 7: Build and run

```bash
make test
./build/demos/demo_astar
```

Expected test result:

```text
astar            17 checks, 0 failed
fsm              9 checks, 0 failed
rng              5 checks, 0 failed
steering         10 checks, 0 failed
vec2             12 checks, 0 failed
ALL TESTS PASSED
```

Expected demo output:

```text

4 directions: 34 cells, 96 cells examined
  ..............................
  ..######################......
  ........................#.....
  ..............#.........#..G..
  ######........#.........#..*..
  .....#........#.....#####***..
  .S***#........#....*******....
  ....*##########....*..........
  ....****************..........
  ..........#########...........

8 directions: 28 cells, 68 cells examined
  ..............................
  ..######################......
  ........................#.....
  ..............#.........#..G..
  ######........#.........#.*...
  .....#........#.....#####*....
  .S...#........#.........**....
  ..*..##########........*......
  ...********************.......
  ..........#########...........
```

How to read the output: the first line of each block gives the number of cells in the path (start and goal included) and how many cells A* closed while searching. On the map, `S` is the start, `G` the goal, `*` the path and `#` the walls. With 4 directions the path has 34 cells and 96 cells were examined; with 8 directions it has 28 cells and 96 drops to 68, because diagonal steps shorten the path and the octile heuristic guides the search better.

## Summary

The agent can now find its way through a level. A game usually combines this with lesson 05: A* gives the list of cells, and the agent uses arrive or seek to walk from one cell center to the next. The next lesson organizes complex decisions with behavior trees.
