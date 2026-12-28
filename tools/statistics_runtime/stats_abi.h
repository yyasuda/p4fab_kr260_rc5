#ifndef P4FAB_STATS_ABI_H
#define P4FAB_STATS_ABI_H

#define P4FAB_STATS_ABI_VERSION "five-port-v1"
#define P4FAB_STATS_PORT_COUNT 5
#define P4FAB_STATS_COUNTERS_PER_PORT 4
#define P4FAB_STATS_COUNTER_COUNT \
    (P4FAB_STATS_PORT_COUNT * P4FAB_STATS_COUNTERS_PER_PORT + 1)

#define P4FAB_STATS_CONTROL 0x000u
#define P4FAB_STATS_DROP_PACKETS_LOW 0x010u
#define P4FAB_STATS_DROP_PACKETS_HIGH 0x014u
#define P4FAB_STATS_PORT_BASE 0x020u
#define P4FAB_STATS_PORT_STRIDE 0x020u

/* symbol, display label, statistics slot, fabric ID, register base */
#define P4FAB_STATS_PORTS(X) \
    X(J10B,     "J10B",      0, 0, 0x020u) \
    X(J10A,     "J10A",      1, 1, 0x040u) \
    X(CPU_GEM2, "CPU/GEM2",  2, 7, 0x060u) \
    X(J10C_GEM1,"J10C/GEM1", 3, 2, 0x080u) \
    X(J10D_GEM0,"J10D/GEM0", 4, 3, 0x0a0u)

#endif
