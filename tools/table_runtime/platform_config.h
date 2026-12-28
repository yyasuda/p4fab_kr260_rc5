#ifndef P4FAB_PLATFORM_CONFIG_H
#define P4FAB_PLATFORM_CONFIG_H
#include <stdint.h>
#ifndef P4FAB_VNP4_PHYS_BASE
#error "P4FAB_VNP4_PHYS_BASE must come from the tracked platform contract"
#endif
#ifndef P4FAB_VNP4_PLATFORM_APERTURE
#error "P4FAB_VNP4_PLATFORM_APERTURE must come from the tracked platform contract"
#endif
#ifndef P4FAB_VNP4_GENERATED_APERTURE
#error "P4FAB_VNP4_GENERATED_APERTURE must come from generated VNP4 configuration"
#endif
#ifndef P4FAB_TARGET_CONFIG_HEADER
#define P4FAB_TARGET_CONFIG_HEADER "vitis_net_p4_core_defs.h"
#endif
#ifndef P4FAB_TARGET_CONFIG_SYMBOL
#define P4FAB_TARGET_CONFIG_SYMBOL XilVitisNetP4TargetConfig_vitis_net_p4_core
#endif
#include P4FAB_TARGET_CONFIG_HEADER
#endif
