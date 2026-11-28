CC := clang
CFLAGS := -std=c11 -Wall -Wextra -Werror -O2 -g -Iinclude
LDFLAGS := -lm

BUILD_DIR := build
SRC_DIR := src
TEST_DIR := tests

SRCS := $(wildcard $(SRC_DIR)/*.c)
OBJS := $(patsubst $(SRC_DIR)/%.c,$(BUILD_DIR)/%.o,$(SRCS))

STATIC_LIB := $(BUILD_DIR)/libecocore.a
SHARED_LIB := $(BUILD_DIR)/libecocore.dylib
TEST_BIN := $(BUILD_DIR)/test_ecocore

.PHONY: all test clean

all: $(STATIC_LIB) $(SHARED_LIB)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/%.o: $(SRC_DIR)/%.c include/eco_core.h $(SRC_DIR)/eco_internal.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -fPIC -c $< -o $@

$(STATIC_LIB): $(OBJS)
	ar rcs $@ $^

$(SHARED_LIB): $(OBJS)
	$(CC) -shared -install_name @rpath/libecocore.dylib $^ $(LDFLAGS) -o $@

$(TEST_BIN): $(TEST_DIR)/test_ecocore.c $(STATIC_LIB)
	$(CC) $(CFLAGS) $< $(STATIC_LIB) $(LDFLAGS) -o $@

test: all $(TEST_BIN)
	./$(TEST_BIN)

clean:
	rm -rf $(BUILD_DIR)
