#ifndef P4FAB_STATS_CORE_H
#define P4FAB_STATS_CORE_H

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include "stats_abi.h"

enum p4fab_stats_action {
    P4FAB_STATS_CLEAR,
    P4FAB_STATS_SHOW,
};

struct p4fab_stats_request {
    enum p4fab_stats_action action;
    bool clear_after_snapshot;
    bool no_snapshot;
};

struct p4fab_stats_io {
    void *context;
    bool (*read32)(void *context, uint32_t offset, uint32_t *value);
    bool (*write32)(void *context, uint32_t offset, uint32_t value);
};

struct p4fab_stats_port {
    const char *label;
    uint32_t slot;
    uint32_t fabric_id;
    uint32_t base;
};

extern const struct p4fab_stats_port p4fab_stats_ports[P4FAB_STATS_PORT_COUNT];
extern const char p4fab_stats_source_identity_marker[];

int p4fab_stats_parse(int argc, char **argv, struct p4fab_stats_request *request);
void p4fab_stats_usage(FILE *stream, const char *program);
int p4fab_stats_write_abi(FILE *stream);
int p4fab_stats_execute(const struct p4fab_stats_request *request,
                         const struct p4fab_stats_io *io, FILE *output);

#endif
