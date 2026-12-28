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
