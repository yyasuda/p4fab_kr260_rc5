# Portable defaults. Override from the command line, environment, or local.mk.
AMD_TOOLS_ROOT ?= /opt/AMD/2026.1
VIVADO_SETTINGS ?= $(AMD_TOOLS_ROOT)/Vivado/settings64.sh
BOOTGEN ?= bootgen
UBOOT_TOOLS ?=
JOBS ?= 8
BUILD_DIR ?= $(PROJECT_ROOT)/build
XILINXD_LICENSE_FILE ?=
TARGET_HOST ?=
TARGET_USER ?=
TARGET_STAGE_DIR ?= /tmp/p4fab-runtime
CROSS_COMPILE ?= aarch64-linux-gnu-
# make runtime-build and make runtime-install only; explained in local.mk.example.
RUNTIME_ROOT ?= $(BUILD_DIR)/runtime-build
RUST_ENV ?=
RUSTUP_TOOLCHAIN ?= 1.90.0
SERVER_UPSTREAM ?=
SERVER_FETCH ?= 1
QEMU_AARCH64 ?= qemu-aarch64
AARCH64_SYSROOT ?= /usr/aarch64-linux-gnu
SERVER_CONFIG ?= $(PROJECT_ROOT)/p4runtime/server/config/server-rc5-nondfx.yaml.example
MGMT_IFACE ?=
GRPC_ADDR ?= $(if $(TARGET_HOST),$(TARGET_HOST):50051)
P4RUNTIME_PYTHON ?=
