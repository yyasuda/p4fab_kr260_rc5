#include <inttypes.h>
#include <stdio.h>
#include "table_common.h"

const char *p4fab_table_mode_name(XilVitisNetP4TableMode mode)
{
    switch (mode) {
    case XIL_VITIS_NET_P4_TABLE_MODE_BCAM: return "BCAM";
    case XIL_VITIS_NET_P4_TABLE_MODE_STCAM: return "STCAM";
    case XIL_VITIS_NET_P4_TABLE_MODE_TCAM: return "TCAM";
    case XIL_VITIS_NET_P4_TABLE_MODE_DCAM: return "DIRECT/DCAM";
    case XIL_VITIS_NET_P4_TABLE_MODE_TINY_BCAM: return "TINY_BCAM";
    case XIL_VITIS_NET_P4_TABLE_MODE_TINY_TCAM: return "TINY_TCAM";
    default: return "UNKNOWN";
    }
}

bool p4fab_table_range(const XilVitisNetP4TargetConfig *target, uint32_t index,
                       uint64_t *low, uint64_t *high)
{
    uint64_t base, next = P4FAB_VNP4_GENERATED_APERTURE;
    uint32_t i;
    if (!target || !low || !high || index >= target->TableListSize ||
        !target->TableListPtr || !target->TableListPtr[index] || next == 0)
        return false;
    base = (uint64_t)target->TableListPtr[index]->Config.CamConfig.BaseAddr;
    for (i = 0; i < target->TableListSize; i++) {
        uint64_t candidate;
        if (!target->TableListPtr[i]) return false;
        candidate = (uint64_t)target->TableListPtr[i]->Config.CamConfig.BaseAddr;
        if (candidate > base && candidate < next) next = candidate;
    }
    if (base >= next) return false;
    *low = base;
    *high = next - 1;
    return true;
}

bool p4fab_validate_address_map(const XilVitisNetP4TargetConfig *target)
{
    uint32_t i;
    if (!target || P4FAB_VNP4_GENERATED_APERTURE == 0 ||
        P4FAB_VNP4_GENERATED_APERTURE > P4FAB_VNP4_PLATFORM_APERTURE) {
        fprintf(stderr, "generated aperture 0x%" PRIx64
                " exceeds platform aperture 0x%" PRIx64 "\n",
                P4FAB_VNP4_GENERATED_APERTURE, P4FAB_VNP4_PLATFORM_APERTURE);
        return false;
    }
    if (target->TableListSize && !target->TableListPtr) return false;
    for (i = 0; i < target->TableListSize; i++) {
        uint64_t low, high;
        if (!p4fab_table_range(target, i, &low, &high) ||
            high >= P4FAB_VNP4_GENERATED_APERTURE ||
            UINT64_MAX - P4FAB_VNP4_PHYS_BASE < high) {
            fprintf(stderr, "invalid address range for table[%" PRIu32 "]\n", i);
            return false;
        }
    }
    return true;
}
