#define _GNU_SOURCE
#include <inttypes.h>
#include <stddef.h>
#include <string.h>
#include "stats_core.h"

#ifndef P4FAB_STATS_SOURCE_IDENTITY
#error "P4FAB_STATS_SOURCE_IDENTITY must be supplied by the build"
#endif

#define PORT_ROW(symbol, label, slot, fabric_id, base) \
    {label, slot, fabric_id, base},
const struct p4fab_stats_port p4fab_stats_ports[P4FAB_STATS_PORT_COUNT] = {
    P4FAB_STATS_PORTS(PORT_ROW)
};
#undef PORT_ROW

const char p4fab_stats_source_identity_marker[] =
    "p4fab_stats_source_identity=" P4FAB_STATS_SOURCE_IDENTITY;

int p4fab_stats_write_abi(FILE *stream)
{
    uint32_t p;

    if (!stream) return -1;
    fprintf(stream, "statistics_abi_version=%s\n", P4FAB_STATS_ABI_VERSION);
    fprintf(stream, "statistics_port_count=%u\n", P4FAB_STATS_PORT_COUNT);
    fprintf(stream, "statistics_counter_count=%u\n", P4FAB_STATS_COUNTER_COUNT);
    fprintf(stream, "statistics_control_offset=0x%03x\n", P4FAB_STATS_CONTROL);
    fprintf(stream, "statistics_drop_packets_offset=0x%03x\n",
            P4FAB_STATS_DROP_PACKETS_LOW);
    fprintf(stream, "statistics_recirc_drop_packets_offset=0x%03x\n",
            P4FAB_STATS_RECIRC_DROP_PACKETS_LOW);
    fprintf(stream, "statistics_port_stride=0x%03x\n", P4FAB_STATS_PORT_STRIDE);
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++)
        fprintf(stream, "statistics_port_%u=%s,%u,%u,0x%03x\n", p,
                p4fab_stats_ports[p].label, p4fab_stats_ports[p].slot,
                p4fab_stats_ports[p].fabric_id, p4fab_stats_ports[p].base);
    fprintf(stream, "statistics_source_identity=%s\n",
            P4FAB_STATS_SOURCE_IDENTITY);
    return ferror(stream) ? -1 : 0;
}

void p4fab_stats_usage(FILE *stream, const char *program)
{
    fprintf(stream, "usage: %s clear\n"
                    "       %s [-c|-n] show\n",
            program, program);
}

int p4fab_stats_parse(int argc, char **argv, struct p4fab_stats_request *request)
{
    int i;
    bool clear = false, no_snapshot = false;

    if (!request || argc < 2) return -1;
    memset(request, 0, sizeof(*request));
    if (argc == 2 && strcmp(argv[1], "clear") == 0) {
        request->action = P4FAB_STATS_CLEAR;
        return 0;
    }
    for (i = 1; i < argc - 1; i++) {
        if (strcmp(argv[i], "-c") == 0) clear = true;
        else if (strcmp(argv[i], "-n") == 0) no_snapshot = true;
        else return -1;
    }
    if (strcmp(argv[argc - 1], "show") != 0 || (clear && no_snapshot))
        return -1;
    request->action = P4FAB_STATS_SHOW;
    request->clear_after_snapshot = clear;
    request->no_snapshot = no_snapshot;
    return 0;
}

static bool read64(const struct p4fab_stats_io *io, uint32_t low_offset,
                   uint64_t *value)
{
    uint32_t low, high;
    if (!io->read32(io->context, low_offset, &low) ||
        !io->read32(io->context, low_offset + 4, &high))
        return false;
    *value = ((uint64_t)high << 32) | low;
    return true;
}

int p4fab_stats_execute(const struct p4fab_stats_request *request,
                         const struct p4fab_stats_io *io, FILE *output)
{
    struct display_port {
        uint32_t slot;
        const char *label;
        uint32_t port_mask;
    };
    static const struct display_port display_ports[] = {
        {1, "J10A", 0x001},
        {0, "J10B", 0x002},
        {3, "J10C/GEM1", 0x004},
        {4, "J10D/GEM0", 0x008},
        {2, "CPU/GEM2", 0x100},
    };
    static const char *const labels[] = {
        "ingress_packets", "ingress_bytes", "egress_packets", "egress_bytes"
    };
    uint64_t values[P4FAB_STATS_PORT_COUNT][P4FAB_STATS_COUNTERS_PER_PORT];
    uint64_t drop_packets, recirc_drop_packets;
    uint32_t p, i, command;

    if (!request || !io || !io->read32 || !io->write32 || !output ||
        (request->clear_after_snapshot && request->no_snapshot))
        return -1;
    if (request->action == P4FAB_STATS_CLEAR)
        return io->write32(io->context, P4FAB_STATS_CONTROL, 2) ? 0 : -1;
    if (request->action != P4FAB_STATS_SHOW) return -1;

    if (!request->no_snapshot) {
        command = request->clear_after_snapshot ? 3 : 1;
        if (!io->write32(io->context, P4FAB_STATS_CONTROL, command)) return -1;
    }
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++) {
        uint32_t base = p4fab_stats_ports[p].base;
        for (i = 0; i < 4; i++)
            if (!read64(io, base + i * 8, &values[p][i])) return -1;
    }
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++) {
        const struct display_port *display = &display_ports[p];
        fprintf(output, "Port %s port_mask=0x%03" PRIx32 "\n",
                display->label, display->port_mask);
        for (i = 0; i < 4; i++)
            fprintf(output, "  %-16s %" PRIu64 "\n", labels[i],
                    values[display->slot][i]);
    }
    if (!read64(io, P4FAB_STATS_DROP_PACKETS_LOW, &drop_packets) ||
        !read64(io, P4FAB_STATS_RECIRC_DROP_PACKETS_LOW, &recirc_drop_packets))
        return -1;
    fprintf(output, "Global\n  %-16s %" PRIu64 "\n",
            "p4_drop_packets", drop_packets);
    fprintf(output, "  %-16s %" PRIu64 "\n",
            "recirc_drop_packets", recirc_drop_packets);
    return 0;
}
