CROSS_COMPILE ?= aarch64-linux-gnu-
CC := $(CROSS_COMPILE)gcc
HOST_CC ?= cc
OUTPUT_DIR ?= ../../../build/software/statistics-tools
HOST_OUTPUT_DIR ?= ../../../build/host-tests/statistics
ABI_METADATA := $(OUTPUT_DIR)/statistics-abi.env
TARGET_TOOL := $(OUTPUT_DIR)/p4fab-stats
HOST_TOOL := $(HOST_OUTPUT_DIR)/p4fab-stats
SOURCE_IDENTITY_FILES := p4fab_stats.c stats_core.c stats_core.h stats_abi.h platform_config.h
SOURCE_IDENTITY := $(shell sha256sum $(SOURCE_IDENTITY_FILES) | sha256sum | cut -d' ' -f1)
ifndef STATS_PHYS_BASE
$(error STATS_PHYS_BASE must be supplied by config/platform.mk)
endif
ifndef STATS_APERTURE
$(error STATS_APERTURE must be supplied by config/platform.mk)
endif
CFLAGS ?= -O2 -g
CFLAGS += -Wall -Wextra -Werror -std=gnu99
CPPFLAGS += -DP4FAB_STATS_PHYS_BASE=UINT64_C\($(STATS_PHYS_BASE)\)
CPPFLAGS += -DP4FAB_STATS_PLATFORM_APERTURE=UINT64_C\($(STATS_APERTURE)\)
CPPFLAGS += -DP4FAB_STATS_SOURCE_IDENTITY=\"$(SOURCE_IDENTITY)\"

.PHONY: all test clean
all: $(TARGET_TOOL) $(ABI_METADATA)

$(TARGET_TOOL): $(SOURCE_IDENTITY_FILES)
	@mkdir -p $(OUTPUT_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) -o $@ p4fab_stats.c stats_core.c

$(HOST_TOOL): $(SOURCE_IDENTITY_FILES)
	@mkdir -p $(HOST_OUTPUT_DIR)
	$(HOST_CC) $(CPPFLAGS) $(CFLAGS) -o $@ p4fab_stats.c stats_core.c

$(ABI_METADATA): $(TARGET_TOOL) $(HOST_TOOL)
	@$(HOST_TOOL) --abi > $@.tmp
	@printf 'statistics_executable_sha256=%s\n' "$$(sha256sum $(TARGET_TOOL) | cut -d' ' -f1)" >> $@.tmp
	@mv $@.tmp $@

test: $(HOST_OUTPUT_DIR)/test_stats $(HOST_TOOL)
	$(HOST_OUTPUT_DIR)/test_stats
	$(HOST_TOOL) --abi | grep -q '^statistics_port_count=5$$'
	$(HOST_TOOL) --abi | grep -q '^statistics_counter_count=22$$'
	$(HOST_TOOL) --abi | grep -q '^statistics_recirc_drop_packets_offset=0x008$$'

$(HOST_OUTPUT_DIR)/test_stats: test_stats.c stats_core.c stats_core.h stats_abi.h
	@mkdir -p $(HOST_OUTPUT_DIR)
	$(HOST_CC) $(CPPFLAGS) -O2 -g -Wall -Wextra -Werror -std=gnu99 -o $@ test_stats.c stats_core.c

clean:
	rm -rf $(OUTPUT_DIR) $(HOST_OUTPUT_DIR)
