# Tracked KR260 platform contract. These are system-integration values, not
# addresses generated from the P4 table configuration.
VNP4_PHYS_BASE := 0xA0000000
VNP4_PLATFORM_RANGE := 0x100000
STATS_PHYS_BASE := 0xA0100000
STATS_PLATFORM_RANGE := 0x1000
GEM0_CONTROL_BASE := 0xA0101000
GEM0_FIFO_STATUS_BASE := 0xA0102000
GEM0_PAUSE_CONFIG_BASE := 0xA0103000
GEM1_CONTROL_BASE := 0xA0104000
GEM1_FIFO_STATUS_BASE := 0xA0105000
GEM1_PAUSE_CONFIG_BASE := 0xA0106000

# Release package identity. Override SOURCE_COMMIT only when packaging an
# already-qualified bitstream built from an earlier source commit.
P4FAB_PACKAGE_REVISION ?= 10
P4FAB_SOURCE_COMMIT ?= $(shell git -C $(PROJECT_ROOT) rev-parse HEAD)
P4FAB_VERILOG_ETHERNET_COMMIT ?= $(shell git -C $(PROJECT_ROOT)/third_party/verilog-ethernet rev-parse HEAD)
P4FAB_VIVADO_VERSION ?= 2026.1
P4FAB_VNP4_VERSION ?= 2.5
