CROSS_COMPILE ?= aarch64-linux-gnu-
CC := $(CROSS_COMPILE)gcc
DRIVER_INSTALL_DIR ?= ../../../build/software/driver
OUTPUT_DIR ?= ../../../build/software/table-tools
TARGET_CONFIG_HEADER ?= vitis_net_p4_core_defs.h
TARGET_CONFIG_SYMBOL ?= XilVitisNetP4TargetConfig_vitis_net_p4_core
VNP4_PHYS_BASE ?= 0xA0000000
PLATFORM_APERTURE ?= 0x2000
GENERATED_APERTURE ?= 0x2000
CFLAGS ?= -O2 -g
CFLAGS += -Wall -Wextra -std=gnu99 -Wno-unused-parameter -Wno-sign-compare
CFLAGS += -Wno-missing-braces -Wno-format-overflow -fgnu89-inline
CPPFLAGS += -I$(DRIVER_INSTALL_DIR)/include
CPPFLAGS += -DP4FAB_TARGET_CONFIG_HEADER='"$(TARGET_CONFIG_HEADER)"'
CPPFLAGS += -DP4FAB_TARGET_CONFIG_SYMBOL=$(TARGET_CONFIG_SYMBOL)
CPPFLAGS += -DP4FAB_VNP4_PHYS_BASE=UINT64_C\($(VNP4_PHYS_BASE)\)
CPPFLAGS += -DP4FAB_VNP4_PLATFORM_APERTURE=UINT64_C\($(PLATFORM_APERTURE)\)
CPPFLAGS += -DP4FAB_VNP4_GENERATED_APERTURE=UINT64_C\($(GENERATED_APERTURE)\)
DRIVER_LIB := $(DRIVER_INSTALL_DIR)/lib/libvitisnetp4drv.a
OBJ_DIR := $(OUTPUT_DIR)/build
COMMON_OBJECT := $(OBJ_DIR)/table_common.o
.PHONY: all clean
all: $(OUTPUT_DIR)/table_info $(OUTPUT_DIR)/table_reset $(OUTPUT_DIR)/table_api_test
$(OUTPUT_DIR)/table_info: $(DRIVER_LIB) $(COMMON_OBJECT) $(OBJ_DIR)/table_info.o
	$(CC) -o $@ $(COMMON_OBJECT) $(OBJ_DIR)/table_info.o $(DRIVER_LIB) -lm
$(OUTPUT_DIR)/table_reset: $(DRIVER_LIB) $(COMMON_OBJECT) $(OBJ_DIR)/table_reset.o
	$(CC) -o $@ $(COMMON_OBJECT) $(OBJ_DIR)/table_reset.o $(DRIVER_LIB) -lm
$(OUTPUT_DIR)/table_api_test: $(DRIVER_LIB) $(COMMON_OBJECT) $(OBJ_DIR)/table_api_test.o
	$(CC) -o $@ $(COMMON_OBJECT) $(OBJ_DIR)/table_api_test.o $(DRIVER_LIB) -lm
$(OBJ_DIR)/%.o: %.c
	@mkdir -p $(dir $@)
	$(CC) $(CPPFLAGS) $(CFLAGS) -MMD -MP -c -o $@ $<
-include $(COMMON_OBJECT:.o=.d) $(OBJ_DIR)/table_info.d $(OBJ_DIR)/table_reset.d $(OBJ_DIR)/table_api_test.d
clean:
	rm -rf $(OBJ_DIR) $(OUTPUT_DIR)/table_info $(OUTPUT_DIR)/table_reset $(OUTPUT_DIR)/table_api_test
