#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include "table_common.h"

int main(void)
{
    XilVitisNetP4TargetConfig *target = &P4FAB_TARGET_CONFIG_SYMBOL;
    uint32_t i;
    if (!p4fab_validate_address_map(target)) return EXIT_FAILURE;
    printf("VNP4 physical base: 0x%08" PRIx64 "\n", P4FAB_VNP4_PHYS_BASE);
    printf("Platform aperture:  0x%08" PRIx64 "\n", P4FAB_VNP4_PLATFORM_APERTURE);
    printf("Generated aperture: 0x%08" PRIx64 "\n", P4FAB_VNP4_GENERATED_APERTURE);
    printf("Table count: %" PRIu32 "\n", target->TableListSize);
    for (i = 0; i < target->TableListSize; i++) {
        XilVitisNetP4TargetTableConfig *table = target->TableListPtr[i];
        uint64_t low, high;
        if (!p4fab_table_range(target, i, &low, &high)) return EXIT_FAILURE;
        printf("\n[%" PRIu32 "]\n", i);
        printf("name:          %s\n", table->NameStringPtr);
        printf("mode:          %s\n", p4fab_table_mode_name(table->Config.Mode));
        printf("local base:    0x%08" PRIx64 "\n", low);
        printf("local high:    0x%08" PRIx64 "\n", high);
        printf("local range:   0x%08" PRIx64 "\n", high - low + 1);
        printf("physical base: 0x%08" PRIx64 "\n", P4FAB_VNP4_PHYS_BASE + low);
        printf("physical high: 0x%08" PRIx64 "\n", P4FAB_VNP4_PHYS_BASE + high);
    }
    if (!target->TableListSize) puts("Nothing to display.");
    return EXIT_SUCCESS;
}
