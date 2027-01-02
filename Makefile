SHELL := /bin/bash
.DEFAULT_GOAL := all

PROJECT_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

# Precedence: command line > environment > config/local.mk > defaults.
-include $(PROJECT_ROOT)/config/local.mk
include $(PROJECT_ROOT)/config/default.mk
include $(PROJECT_ROOT)/config/platform.mk

BUILD_DIR := $(abspath $(BUILD_DIR))
P4_XCI := $(BUILD_DIR)/p4/vivado_project/ip/vitis_net_p4_core/vitis_net_p4_core.xci
P4_IP_DIR := $(dir $(P4_XCI))
P4_MAIN_JSON := $(P4_IP_DIR)/main.json
P4INFO_JSON := $(BUILD_DIR)/p4/p4info/p4fab.p4info.json
P4_RUNTIME_ENV := $(BUILD_DIR)/p4/runtime-config.env
P4_OUTPUTS := $(P4_XCI) $(P4_MAIN_JSON) $(P4INFO_JSON) $(P4_RUNTIME_ENV)
P4_POLICY := $(PROJECT_ROOT)/tcl/vnp4_table_ram_style_policy.tcl
P4_INPUT_IDENTITY := $(BUILD_DIR)/p4/input-identity.env
P4_PROVENANCE := $(BUILD_DIR)/p4/provenance.env
P4_GENERATION_GUARD := $(BUILD_DIR)/p4/generation-guard.txt
P4_STAMP := $(BUILD_DIR)/stamps/p4.stamp
P4_DRIVERS_STAMP := $(BUILD_DIR)/stamps/p4-drivers.stamp
TABLE_TOOLS_STAMP := $(BUILD_DIR)/stamps/table-tools.stamp
SYNTH_STAMP := $(BUILD_DIR)/stamps/synth.stamp
SIGNOFF_STAMP := $(BUILD_DIR)/stamps/signoff.stamp
BIT_FILE := $(BUILD_DIR)/artifacts/p4fab_kr260.bit
XSA_FILE := $(BUILD_DIR)/artifacts/p4fab_kr260.xsa
DRIVER_SOURCE_DIR := $(P4_IP_DIR)/src/sw/drivers
DRIVER_BUILD_DIR := $(BUILD_DIR)/software/driver-build
DRIVER_INSTALL_DIR := $(BUILD_DIR)/software/driver
DRIVER_LIB := $(DRIVER_INSTALL_DIR)/lib/libvitisnetp4drv.a
DRIVER_SHARED_LIB := $(DRIVER_INSTALL_DIR)/lib/libvitisnetp4drv.so
DRIVER_DEFS := $(DRIVER_INSTALL_DIR)/include/vitis_net_p4_core_defs.h
TABLE_TOOLS_DIR := $(BUILD_DIR)/software/table-tools
TABLE_INFO := $(TABLE_TOOLS_DIR)/table_info
TABLE_RESET := $(TABLE_TOOLS_DIR)/table_reset
TABLE_API_TEST := $(TABLE_TOOLS_DIR)/table_api_test
STATS_TOOLS_DIR := $(BUILD_DIR)/software/statistics-tools
STATS_TOOL := $(STATS_TOOLS_DIR)/p4fab-stats
STATS_ABI := $(STATS_TOOLS_DIR)/statistics-abi.env
STATS_TOOLS_STAMP := $(BUILD_DIR)/stamps/statistics-tools.stamp
RUNTIME_DIR := $(BUILD_DIR)/runtime/release
RUNTIME_BIN := $(RUNTIME_DIR)/p4fab_kr260.bit.bin
RUNTIME_MANIFEST := $(RUNTIME_DIR)/runtime-manifest
RUNTIME_SHA256SUMS := $(RUNTIME_DIR)/SHA256SUMS
FIVE_PORT_GENERATION ?= 0x085E0001
FIVE_PORT_FIT_CONFIGURATION ?= conf-1
FIVE_PORT_BUILD_DIR ?= $(BUILD_DIR)/five-port
FIVE_PORT_BIT := $(FIVE_PORT_BUILD_DIR)/artifacts/p4fab_five_port.bit
FIVE_PORT_STATS_RTL_IDENTITY := $(FIVE_PORT_BUILD_DIR)/reports/statistics_rtl_identity.txt
FIVE_PORT_XSA := $(FIVE_PORT_BUILD_DIR)/artifacts/p4fab_five_port.xsa
FIVE_PORT_STAMP := $(FIVE_PORT_BUILD_DIR)/stamps/implementation.stamp
FIVE_PORT_RUNTIME_DIR := $(FIVE_PORT_BUILD_DIR)/runtime/release
FIVE_PORT_RUNTIME_STAMP := $(FIVE_PORT_RUNTIME_DIR)/.complete
STAGE_B_MARKER := $(FIVE_PORT_BUILD_DIR)/stage-b-settings.marker
HARDWARE_ABI_DESCRIPTOR := $(PROJECT_ROOT)/linux-platform/manifests/hardware-abi.env
FIVE_PORT_RTL_SOURCES := $(wildcard $(PROJECT_ROOT)/rtl/*.sv) $(wildcard $(PROJECT_ROOT)/rtl/*.v) \
	$(wildcard $(PROJECT_ROOT)/rtl/five_port/*.sv)
INSTALL_SCRIPT := $(PROJECT_ROOT)/scripts/install_five_port_runtime.sh
IMPL_RUN ?= impl_1
IMPL_STRATEGY ?= Vivado Implementation Defaults

RTL_SOURCES := $(wildcard $(PROJECT_ROOT)/rtl/*.sv) $(wildcard $(PROJECT_ROOT)/rtl/*.v)
XDC_SOURCES := $(wildcard $(PROJECT_ROOT)/constraints/*.xdc)
SYNTH_SOURCES := $(PROJECT_ROOT)/tcl/build.tcl \
	$(PROJECT_ROOT)/tcl/apply_impl_constraints.tcl \
	$(RTL_SOURCES) $(XDC_SOURCES)

export P4FAB_BUILD_DIR := $(BUILD_DIR)
export P4FAB_VNP4_XCI := $(P4_XCI)
export P4FAB_VNP4_PHYS_BASE := $(VNP4_PHYS_BASE)
export P4FAB_VNP4_PLATFORM_RANGE := $(VNP4_PLATFORM_RANGE)
export P4FAB_STATS_PHYS_BASE := $(STATS_PHYS_BASE)
export P4FAB_STATS_PLATFORM_RANGE := $(STATS_PLATFORM_RANGE)
export P4FAB_GEM0_CONTROL_BASE := $(GEM0_CONTROL_BASE)
export P4FAB_GEM0_FIFO_STATUS_BASE := $(GEM0_FIFO_STATUS_BASE)
export P4FAB_GEM0_PAUSE_CONFIG_BASE := $(GEM0_PAUSE_CONFIG_BASE)
export P4FAB_GEM1_CONTROL_BASE := $(GEM1_CONTROL_BASE)
export P4FAB_GEM1_FIFO_STATUS_BASE := $(GEM1_FIFO_STATUS_BASE)
export P4FAB_GEM1_PAUSE_CONFIG_BASE := $(GEM1_PAUSE_CONFIG_BASE)
export STAGE1G4_JOBS := $(JOBS)
export P4FAB_IMPL_RUN := $(IMPL_RUN)
export P4FAB_IMPL_STRATEGY := $(IMPL_STRATEGY)
export XILINXD_LICENSE_FILE
# Optional, no default: the date that Stage B records.  Exported, so that a value of config/local.mk counts like one of the environment.
export P4FAB_SOURCE_DATE_EPOCH

# DFX P4 development workflow.  Deployment is dry-run by default and requires
# an explicit table configuration script; see DFX_DEVELOPMENT.md.
DFX_P4 ?= $(PROJECT_ROOT)/p4/main.p4
DFX_PROGRAM ?= $(basename $(notdir $(DFX_P4)))
DFX_TABLE_CONFIG ?=
DFX_DRY_RUN ?= 1
DFX_TARGET ?= ubuntu@kria
DFX_REMOTE_RUNTIME ?= /home/ubuntu/08a_reset_run6
DFX_THREADS ?= 12
DFX_WORKFLOW := $(PROJECT_ROOT)/scripts/dfx_workflow

.PHONY: all help build deploy replace status dfx-full-load dfx-restore check-tools check-structure p4 p4-drivers table-tools statistics-tools host-stats-test vivado bitstream runtime runtime-build runtime-install runtime-build-inputs five-port-hardware five-port-runtime five-port-dependency-test FORCE install host-test check-platform dfx-dry-run-only clean distclean

FORCE:

all: check-tools runtime

help:
	@$(DFX_WORKFLOW)/help.sh

build:
	@DFX_P4="$(DFX_P4)" DFX_PROGRAM="$(DFX_PROGRAM)" DFX_THREADS="$(DFX_THREADS)" \
	  $(DFX_WORKFLOW)/build.sh

# DFX is not part of RC5.x: its bitstreams have another hardware ABI than the Linux platform.
dfx-dry-run-only:
	@[[ "$(DFX_DRY_RUN)" != 0 ]] || { echo "DFX cannot be loaded on the RC5.x Linux platform (another hardware ABI); see DFX_DEVELOPMENT.md" >&2; exit 2; }

deploy: dfx-dry-run-only
	@DFX_PROGRAM="$(DFX_PROGRAM)" DFX_TABLE_CONFIG="$(DFX_TABLE_CONFIG)" \
	  DFX_DRY_RUN="$(DFX_DRY_RUN)" DFX_TARGET="$(DFX_TARGET)" \
	  DFX_REMOTE_RUNTIME="$(DFX_REMOTE_RUNTIME)" \
	  $(DFX_WORKFLOW)/deploy.sh

replace: dfx-dry-run-only
	@$(MAKE) --no-print-directory build DFX_P4="$(DFX_P4)" DFX_PROGRAM="$(DFX_PROGRAM)" DFX_THREADS="$(DFX_THREADS)"
	@$(MAKE) --no-print-directory deploy DFX_PROGRAM="$(DFX_PROGRAM)" \
	  DFX_TABLE_CONFIG="$(DFX_TABLE_CONFIG)" DFX_DRY_RUN="$(DFX_DRY_RUN)" \
	  DFX_TARGET="$(DFX_TARGET)" DFX_REMOTE_RUNTIME="$(DFX_REMOTE_RUNTIME)"

status:
	@DFX_PROGRAM="$(DFX_PROGRAM)" DFX_DRY_RUN="$(DFX_DRY_RUN)" \
	  DFX_TARGET="$(DFX_TARGET)" $(DFX_WORKFLOW)/status.sh

dfx-full-load: dfx-dry-run-only
	@DFX_DRY_RUN="$(DFX_DRY_RUN)" DFX_TARGET="$(DFX_TARGET)" DFX_REMOTE_RUNTIME="$(DFX_REMOTE_RUNTIME)" $(DFX_WORKFLOW)/full_load.sh

dfx-restore: dfx-dry-run-only
	@DFX_DRY_RUN="$(DFX_DRY_RUN)" DFX_TARGET="$(DFX_TARGET)" DFX_REMOTE_RUNTIME="$(DFX_REMOTE_RUNTIME)" $(DFX_WORKFLOW)/restore.sh

check-tools: check-structure
	@$(PROJECT_ROOT)/scripts/check_standalone.sh $(PROJECT_ROOT)
	@$(PROJECT_ROOT)/target/p4fab-load --check-paths
	@VIVADO_SETTINGS="$(VIVADO_SETTINGS)" BOOTGEN="$(BOOTGEN)" \
	  CROSS_COMPILE="$(CROSS_COMPILE)" \
	  XILINXD_LICENSE_FILE="$(XILINXD_LICENSE_FILE)" \
	  $(PROJECT_ROOT)/scripts/check_tools.sh

check-structure: check-platform
	@$(PROJECT_ROOT)/scripts/check_five_port_source_structure.sh

# The Linux platform that this source needs: pinned version, ABI and SHA-256.
check-platform:
	@$(PROJECT_ROOT)/scripts/check_platform_compatibility.sh

# Tests that need neither Vivado nor a KR260; optional inputs: tests/run_host_tests.sh.
host-test:
	@$(PROJECT_ROOT)/tests/run_host_tests.sh

check-05a1-legacy:
	@$(PROJECT_ROOT)/scripts/check_05a1_source_structure.sh

p4: $(P4_OUTPUTS) $(P4_PROVENANCE) $(P4_GENERATION_GUARD)

$(P4_INPUT_IDENTITY): FORCE $(PROJECT_ROOT)/scripts/p4_input_identity.sh
	@$(PROJECT_ROOT)/scripts/p4_input_identity.sh $(PROJECT_ROOT) $@ >/dev/null

$(P4_OUTPUTS) &: $(PROJECT_ROOT)/p4/main.p4 $(PROJECT_ROOT)/tcl/generate_p4_ip.tcl \
	$(P4_POLICY) $(PROJECT_ROOT)/config/platform.mk $(P4_INPUT_IDENTITY) | $(BUILD_DIR)/stamps
	@mkdir -p $(BUILD_DIR)/p4 $(BUILD_DIR)/logs
	@rm -f $(P4_GENERATION_GUARD)
	@$(PROJECT_ROOT)/scripts/run_vivado.sh "$(VIVADO_SETTINGS)" \
	  -mode batch -nolog -nojournal -notrace \
	  -source $(PROJECT_ROOT)/tcl/generate_p4_ip.tcl \
	  -log $(BUILD_DIR)/logs/p4_generate.log
	@test -s $(P4_XCI)
	@test -s $(P4_MAIN_JSON)
	@test -s $(P4INFO_JSON)
	@test -s $(P4_RUNTIME_ENV)
	@touch $(P4_STAMP)

$(P4_PROVENANCE): $(P4_OUTPUTS) $(P4_INPUT_IDENTITY) $(PROJECT_ROOT)/scripts/write_p4_provenance.sh
	@$(PROJECT_ROOT)/scripts/write_p4_provenance.sh $(PROJECT_ROOT) $(BUILD_DIR) $@ >/dev/null

# The result file is written only when every check passes, so a failed check runs again next time.
$(P4_GENERATION_GUARD): $(P4_OUTPUTS) $(P4_PROVENANCE) $(PROJECT_ROOT)/scripts/check_p4_generation.sh \
	$(PROJECT_ROOT)/scripts/check_p4_metadata_layout.py
	@rm -f $@ $@.tmp
	@$(PROJECT_ROOT)/scripts/check_p4_generation.sh $(PROJECT_ROOT) $(BUILD_DIR) > $@.tmp || { rm -f $@.tmp; exit 1; }
	@mv $@.tmp $@
	@cat $@

# The driver Makefile that AMD generates includes its own x86.mak.  Only the compiler commands are
# overridden here; no AMD file is copied into this repository.
p4-drivers: $(DRIVER_LIB) $(DRIVER_SHARED_LIB) $(DRIVER_DEFS)

$(DRIVER_LIB) $(DRIVER_SHARED_LIB) $(DRIVER_DEFS) &: $(P4_OUTPUTS) | $(BUILD_DIR)/stamps
	@mkdir -p $(DRIVER_BUILD_DIR) $(DRIVER_INSTALL_DIR)
	@$(PROJECT_ROOT)/scripts/run_make.sh -C $(DRIVER_SOURCE_DIR) \
	  COMPILE=$(CROSS_COMPILE)gcc STATIC_LINK=$(CROSS_COMPILE)ar DYNAMIC_LINK=$(CROSS_COMPILE)gcc \
	  BUILD_ROOT=$(DRIVER_BUILD_DIR) INSTALL_ROOT=$(DRIVER_INSTALL_DIR) \
	  VARIANT=release install_static_lib install_dynamic_lib install_lib_headers
	@test -s $(DRIVER_LIB)
	@test -s $(DRIVER_SHARED_LIB)
	@$(CROSS_COMPILE)readelf -h $(DRIVER_BUILD_DIR)/target/obj/vitis_net_p4_core_defs.o | \
	  grep -q 'Machine:.*AArch64'
	@$(CROSS_COMPILE)readelf -h $(DRIVER_SHARED_LIB) | grep -q 'Machine:.*AArch64'
	@$(CROSS_COMPILE)nm -D --defined-only $(DRIVER_SHARED_LIB) | \
	  grep -q 'XilVitisNetP4TargetConfig_vitis_net_p4_core'
	@touch $(DRIVER_LIB) $(DRIVER_INSTALL_DIR)/include/*.h
	@touch $(P4_DRIVERS_STAMP)

table-tools: $(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST)

$(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST) &: $(DRIVER_LIB) $(DRIVER_DEFS) \
	$(wildcard $(PROJECT_ROOT)/tools/table_runtime/*.c) \
	$(wildcard $(PROJECT_ROOT)/tools/table_runtime/*.h) \
	$(PROJECT_ROOT)/tools/table_runtime/Makefile | $(BUILD_DIR)/stamps
	@. $(P4_RUNTIME_ENV); \
	  $(PROJECT_ROOT)/scripts/run_make.sh -C $(PROJECT_ROOT)/tools/table_runtime \
	    CROSS_COMPILE=$(CROSS_COMPILE) \
	    DRIVER_INSTALL_DIR=$(DRIVER_INSTALL_DIR) \
	    OUTPUT_DIR=$(TABLE_TOOLS_DIR) \
	    TARGET_CONFIG_HEADER=$$P4FAB_TARGET_CONFIG_HEADER \
	    TARGET_CONFIG_SYMBOL=$$P4FAB_TARGET_CONFIG_SYMBOL \
	    VNP4_PHYS_BASE=$(VNP4_PHYS_BASE) \
	    PLATFORM_APERTURE=$(VNP4_PLATFORM_RANGE) \
	    GENERATED_APERTURE=$$P4FAB_GENERATED_APERTURE
	@file $(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST) | grep -c 'ARM aarch64' | grep -q '^3$$'
	@touch $(TABLE_TOOLS_STAMP)

statistics-tools: $(STATS_TOOL) $(STATS_ABI)

$(STATS_TOOL) $(STATS_ABI) &: $(wildcard $(PROJECT_ROOT)/tools/statistics_runtime/*.c) \
	$(wildcard $(PROJECT_ROOT)/tools/statistics_runtime/*.h) \
	$(PROJECT_ROOT)/tools/statistics_runtime/Makefile \
	$(PROJECT_ROOT)/config/platform.mk | $(BUILD_DIR)/stamps
	@$(PROJECT_ROOT)/scripts/run_make.sh -C $(PROJECT_ROOT)/tools/statistics_runtime \
		CROSS_COMPILE=$(CROSS_COMPILE) OUTPUT_DIR=$(STATS_TOOLS_DIR) \
		HOST_OUTPUT_DIR=$(BUILD_DIR)/host-tests/statistics \
		STATS_PHYS_BASE=$(STATS_PHYS_BASE) STATS_APERTURE=$(STATS_PLATFORM_RANGE)
	@file $(STATS_TOOL) | grep -q 'ARM aarch64'
	@$(PROJECT_ROOT)/scripts/verify_statistics_abi.sh $(STATS_TOOL) $(STATS_ABI) >/dev/null
	@touch $(STATS_TOOLS_STAMP)

host-stats-test:
	@$(PROJECT_ROOT)/scripts/run_make.sh -C $(PROJECT_ROOT)/tools/statistics_runtime test \
		HOST_OUTPUT_DIR=$(BUILD_DIR)/host-tests/statistics \
		STATS_PHYS_BASE=$(STATS_PHYS_BASE) STATS_APERTURE=$(STATS_PLATFORM_RANGE)

$(SYNTH_STAMP): $(P4_OUTPUTS) $(SYNTH_SOURCES) $(PROJECT_ROOT)/config/platform.mk | $(BUILD_DIR)/stamps
	@mkdir -p $(BUILD_DIR)/logs
	@$(PROJECT_ROOT)/scripts/run_vivado.sh "$(VIVADO_SETTINGS)" \
	  -mode batch -nolog -nojournal -notrace \
	  -source $(PROJECT_ROOT)/tcl/build.tcl \
	  -log $(BUILD_DIR)/logs/vivado_synth.log
	@touch $@

$(SIGNOFF_STAMP): $(SYNTH_STAMP) $(PROJECT_ROOT)/tcl/run_impl_signoff.tcl | $(BUILD_DIR)/stamps
	@$(PROJECT_ROOT)/scripts/run_vivado.sh "$(VIVADO_SETTINGS)" \
	  -mode batch -nolog -nojournal -notrace \
	  -source $(PROJECT_ROOT)/tcl/run_impl_signoff.tcl \
	  -log $(BUILD_DIR)/logs/vivado_impl_signoff.log
	@test -s $(BUILD_DIR)/reports/implementation_signoff.txt
	@touch $@

vivado: $(SIGNOFF_STAMP)

$(BIT_FILE) $(XSA_FILE) &: $(SIGNOFF_STAMP) $(PROJECT_ROOT)/tcl/export_artifacts.tcl
	@$(PROJECT_ROOT)/scripts/run_vivado.sh "$(VIVADO_SETTINGS)" \
	  -mode batch -nolog -nojournal -notrace \
	  -source $(PROJECT_ROOT)/tcl/export_artifacts.tcl \
	  -log $(BUILD_DIR)/logs/vivado_artifact_export.log
	@test -s $(BIT_FILE) && test -s $(XSA_FILE)

bitstream: $(BIT_FILE)

$(RUNTIME_BIN) $(RUNTIME_MANIFEST) $(RUNTIME_SHA256SUMS) &: \
	$(BIT_FILE) $(XSA_FILE) $(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST) $(STATS_TOOL) $(P4_MAIN_JSON) $(P4INFO_JSON) \
	$(DRIVER_LIB) $(DRIVER_DEFS) $(P4_RUNTIME_ENV) \
	$(PROJECT_ROOT)/p4/main.p4 $(PROJECT_ROOT)/scripts/package_runtime.sh
	@VIVADO_SETTINGS="$(VIVADO_SETTINGS)" BOOTGEN="$(BOOTGEN)" \
	  P4FAB_PACKAGE_REVISION="$(P4FAB_PACKAGE_REVISION)" \
	  P4FAB_SOURCE_COMMIT="$(P4FAB_SOURCE_COMMIT)" \
	  P4FAB_VERILOG_ETHERNET_COMMIT="$(P4FAB_VERILOG_ETHERNET_COMMIT)" \
	  P4FAB_VIVADO_VERSION="$(P4FAB_VIVADO_VERSION)" P4FAB_VNP4_VERSION="$(P4FAB_VNP4_VERSION)" \
	  $(PROJECT_ROOT)/scripts/package_runtime.sh \
	  $(BIT_FILE) $(XSA_FILE) $(P4_MAIN_JSON) $(P4INFO_JSON) \
	  $(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST) $(STATS_TOOL) $(PROJECT_ROOT)/p4/main.p4 \
	  $(DRIVER_LIB) $(DRIVER_DEFS) $(P4_RUNTIME_ENV) \
	  $(VNP4_PHYS_BASE) $(VNP4_PLATFORM_RANGE) \
	  $(STATS_PHYS_BASE) $(STATS_PLATFORM_RANGE) $(RUNTIME_DIR)

# Reproducible final five-port path.  The VNP4 XCI and runtime metadata are
# prerequisites of the same graph, preventing historical-XCI fallback.
$(FIVE_PORT_STAMP): $(P4_OUTPUTS) $(P4_PROVENANCE) $(P4_GENERATION_GUARD) \
	$(PROJECT_ROOT)/tcl/build_five_port.tcl \
	$(PROJECT_ROOT)/tcl/debug_core_guard.tcl \
	$(PROJECT_ROOT)/tcl/apply_five_port_impl_constraints.tcl \
	$(FIVE_PORT_RTL_SOURCES) \
	$(PROJECT_ROOT)/constraints/stage1g4_five_port_final.xdc \
	$(PROJECT_ROOT)/constraints/pause_config_mailbox_five_port.xdc
	@mkdir -p $(FIVE_PORT_BUILD_DIR)/stamps $(FIVE_PORT_BUILD_DIR)/logs $(FIVE_PORT_BUILD_DIR)/reports
	@$(PROJECT_ROOT)/scripts/statistics_rtl_identity.sh sources $(PROJECT_ROOT) $(FIVE_PORT_STATS_RTL_IDENTITY)
	@P4FAB_BUILD_DIR=$(FIVE_PORT_BUILD_DIR) \
	 P4FAB_VNP4_XCI=$(P4_XCI) P4FAB_GENERATION=$(FIVE_PORT_GENERATION) \
	 P4FAB_VNP4_PHYS_BASE=$(VNP4_PHYS_BASE) P4FAB_VNP4_PLATFORM_RANGE=$(VNP4_PLATFORM_RANGE) \
	 P4FAB_STATS_PHYS_BASE=$(STATS_PHYS_BASE) P4FAB_STATS_PLATFORM_RANGE=$(STATS_PLATFORM_RANGE) \
	 P4FAB_J10B_RX_IDELAY_PS=900 STAGE1G4_JOBS=$(JOBS) \
	 $(PROJECT_ROOT)/scripts/run_vivado.sh "$(VIVADO_SETTINGS)" \
	   -mode batch -nolog -nojournal -notrace \
	   -source $(PROJECT_ROOT)/tcl/build_five_port.tcl \
	   -log $(FIVE_PORT_BUILD_DIR)/logs/vivado_five_port.log
	@test -s $(FIVE_PORT_BIT) && test -s $(FIVE_PORT_XSA)
	@$(PROJECT_ROOT)/scripts/statistics_rtl_identity.sh bitstream $(PROJECT_ROOT) $(FIVE_PORT_BIT) $(FIVE_PORT_STATS_RTL_IDENTITY)
	@touch $@

five-port-hardware: $(FIVE_PORT_STAMP)
	@$(PROJECT_ROOT)/scripts/verify_p4_provenance.sh $(PROJECT_ROOT) $(BUILD_DIR)

# Stage A: matching build inputs only. TargetConfig is generated separately
# by the AArch64 vnp4rs flow and is intentionally not a prerequisite here.
runtime-build-inputs: check-platform p4 p4-drivers table-tools statistics-tools five-port-hardware
	@echo "RUNTIME_BUILD_INPUTS_PASS build=$(FIVE_PORT_BUILD_DIR)"

# An explicitly given TargetConfig or revision that differs from the finished package makes it out of date.
$(STAGE_B_MARKER): FORCE
	@$(PROJECT_ROOT)/scripts/stage_b_freshness.sh $(FIVE_PORT_RUNTIME_DIR) $@ "$${P4FAB_TARGET_CONFIG:-}" \
	  "$(if $(filter environment command,$(origin P4FAB_PACKAGE_REVISION)),$(P4FAB_PACKAGE_REVISION))" \
	  "$(P4FAB_SOURCE_DATE_EPOCH)"

$(FIVE_PORT_RUNTIME_STAMP): $(STAGE_B_MARKER) $(FIVE_PORT_STAMP) $(P4_PROVENANCE) $(TABLE_INFO) $(TABLE_RESET) $(TABLE_API_TEST) $(STATS_TOOL) $(STATS_ABI) \
	$(P4_MAIN_JSON) $(P4INFO_JSON) $(DRIVER_LIB) $(DRIVER_DEFS) $(P4_RUNTIME_ENV) \
	$(PROJECT_ROOT)/scripts/package_five_port_runtime.sh \
	$(PROJECT_ROOT)/scripts/verify_statistics_abi.sh \
	$(PROJECT_ROOT)/scripts/verify_runtime_statistics.sh \
	$(PROJECT_ROOT)/scripts/statistics_rtl_identity.sh \
	$(PROJECT_ROOT)/scripts/check_platform_compatibility.sh \
	$(PROJECT_ROOT)/scripts/verify_platform_contract.py \
	$(PROJECT_ROOT)/scripts/verify_fpga_abi.py \
	$(PROJECT_ROOT)/config/platform-compatibility.env \
	$(PROJECT_ROOT)/linux-platform/manifests/csr-register-layout.tsv \
	$(PROJECT_ROOT)/linux-platform/scripts/verify-hardware-abi.sh \
	$(HARDWARE_ABI_DESCRIPTOR) \
	$(wildcard $(PROJECT_ROOT)/runtime/five_port/*)
	@VIVADO_SETTINGS="$(VIVADO_SETTINGS)" BOOTGEN="$(BOOTGEN)" \
	 P4FAB_GENERATION=$(FIVE_PORT_GENERATION) \
	 P4FAB_FIT_CONFIGURATION=$(FIVE_PORT_FIT_CONFIGURATION) \
	 P4FAB_TARGET_CONFIG="$${P4FAB_TARGET_CONFIG:-}" \
	 P4FAB_SOURCE_COMMIT="$(P4FAB_SOURCE_COMMIT)" \
	 P4FAB_VERILOG_ETHERNET_COMMIT="$(P4FAB_VERILOG_ETHERNET_COMMIT)" \
	 $(PROJECT_ROOT)/scripts/package_five_port_runtime.sh \
	   $(PROJECT_ROOT) $(FIVE_PORT_BUILD_DIR) $(FIVE_PORT_RUNTIME_DIR)

five-port-runtime: $(FIVE_PORT_RUNTIME_STAMP)
	@$(PROJECT_ROOT)/scripts/verify_p4_provenance.sh $(PROJECT_ROOT) $(BUILD_DIR)

# RC3 standard runtime.  There is no fallback to the historical three-port
# package or statistics ABI.
runtime: check-tools five-port-runtime

# The whole standard path in two steps; see RUNTIME_BUILD_PROCEDURE.md.  runtime-build never contacts a
# KR260, and runtime-install never builds.
runtime-build runtime-install:
	@RUNTIME_ROOT="$(RUNTIME_ROOT)" BUILD_MAKE="$(MAKE_COMMAND)" JOBS="$(JOBS)" VIVADO_SETTINGS="$(VIVADO_SETTINGS)" BOOTGEN="$(BOOTGEN)" \
	  CROSS_COMPILE="$(CROSS_COMPILE)" GENERATION="$(FIVE_PORT_GENERATION)" FIT_CONFIGURATION="$(FIVE_PORT_FIT_CONFIGURATION)" \
	  PACKAGE_REVISION="$(P4FAB_PACKAGE_REVISION)" SOURCE_COMMIT="$(P4FAB_SOURCE_COMMIT)" VERILOG_ETHERNET_COMMIT="$(P4FAB_VERILOG_ETHERNET_COMMIT)" \
	  RUST_ENV="$(RUST_ENV)" RUSTUP_TOOLCHAIN="$(RUSTUP_TOOLCHAIN)" SERVER_UPSTREAM="$(SERVER_UPSTREAM)" SERVER_FETCH="$(SERVER_FETCH)" \
	  QEMU_AARCH64="$(QEMU_AARCH64)" AARCH64_SYSROOT="$(AARCH64_SYSROOT)" SERVER_CONFIG="$(SERVER_CONFIG)" \
	  TARGET_HOST="$(TARGET_HOST)" TARGET_USER="$(TARGET_USER)" MGMT_IFACE="$(MGMT_IFACE)" TARGET_STAGE_DIR="$(TARGET_STAGE_DIR)" \
	  GRPC_ADDR="$(GRPC_ADDR)" P4RUNTIME_PYTHON="$(P4RUNTIME_PYTHON)" \
	  $(PROJECT_ROOT)/scripts/runtime_workflow.sh $(@:runtime-%=%)

five-port-dependency-test:
	@$(PROJECT_ROOT)/scripts/test_five_port_dependencies.sh $(PROJECT_ROOT) $(BUILD_DIR)

# Build remains the owner of package generation; the install script delegates
# the KR260 lifecycle sequence to target/install_runtime_remote.sh.
install: runtime
	@TARGET_HOST="$(TARGET_HOST)" TARGET_USER="$(TARGET_USER)" \
	  TARGET_STAGE_DIR="$(TARGET_STAGE_DIR)" \
	  $(INSTALL_SCRIPT) $(FIVE_PORT_RUNTIME_DIR)

$(BUILD_DIR)/stamps:
	@mkdir -p $@

clean:
	@$(PROJECT_ROOT)/scripts/clean_build.sh intermediate $(BUILD_DIR)

distclean:
	@$(PROJECT_ROOT)/scripts/clean_build.sh all $(BUILD_DIR)
