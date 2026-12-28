#ifndef P4FAB_TABLE_COMMON_H
#define P4FAB_TABLE_COMMON_H
#include <stdbool.h>
#include <stdint.h>
#include "platform_config.h"
const char *p4fab_table_mode_name(XilVitisNetP4TableMode mode);
bool p4fab_table_range(const XilVitisNetP4TargetConfig *, uint32_t, uint64_t *, uint64_t *);
bool p4fab_validate_address_map(const XilVitisNetP4TargetConfig *);
#endif
