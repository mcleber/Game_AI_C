# Makefile - builds the Game AI library, its tests, demos and the Godot extension.
# Requires GCC 14 or later (C23 support).
#
#   make            build the library, tests and demos
#   make test       build and run all tests
#   make demos      build the terminal demos
#   make godot      build the Godot extension (needs godot/extension/src/gdextension_interface.h)
#   make clean      remove everything that was built

CC      := gcc
CFLAGS  := -std=c23 -Wall -Wextra -Wpedantic -O2 -g -Icore/include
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
