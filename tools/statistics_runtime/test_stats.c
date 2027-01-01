#define _GNU_SOURCE
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "stats_core.h"

struct fake_context {
    uint32_t words[0x1000 / 4];
    uint32_t reads[64], writes[8], write_values[8];
    size_t read_count, write_count;
    char events[72];
    size_t event_count;
};

static bool fake_read(void *opaque, uint32_t offset, uint32_t *value)
{
    struct fake_context *c = opaque;
    if (!c || !value || (offset & 3) || offset >= sizeof(c->words) ||
        c->read_count >= sizeof(c->reads) / sizeof(c->reads[0])) return false;
    c->reads[c->read_count++] = offset;
    c->events[c->event_count++] = 'R';
    *value = c->words[offset / 4];
    return true;
}

static bool fake_write(void *opaque, uint32_t offset, uint32_t value)
{
    struct fake_context *c = opaque;
    if (!c || (offset & 3) || offset >= sizeof(c->words) ||
        c->write_count >= sizeof(c->writes) / sizeof(c->writes[0])) return false;
    c->writes[c->write_count] = offset;
    c->write_values[c->write_count++] = value;
    c->events[c->event_count++] = 'W';
    c->words[offset / 4] = value;
    return true;
}

static void fail(const char *message)
{
    fprintf(stderr, "FAIL: %s\n", message);
    exit(EXIT_FAILURE);
}

static void expect(bool condition, const char *message)
{
    if (!condition) fail(message);
}

static void set64(struct fake_context *c, uint32_t offset, uint64_t value)
{
    c->words[offset / 4] = (uint32_t)value;
    c->words[offset / 4 + 1] = (uint32_t)(value >> 32);
}

static char *execute_capture(struct fake_context *c,
                             const struct p4fab_stats_request *request,
                             int *result)
{
    struct p4fab_stats_io io = {c, fake_read, fake_write};
    char *text = NULL;
    size_t size = 0;
    FILE *stream = open_memstream(&text, &size);
    if (!stream) fail("open_memstream");
    *result = p4fab_stats_execute(request, &io, stream);
    fclose(stream);
    return text;
}

int main(void)
{
    struct fake_context c = {0};
    struct p4fab_stats_request request;
    char *text;
    char *clear_argv[] = {"p4fab-stats", "clear"};
    char *show_argv[] = {"p4fab-stats", "show"};
    char *clear_show_argv[] = {"p4fab-stats", "-c", "show"};
    char *no_snapshot_argv[] = {"p4fab-stats", "-n", "show"};
    char *bad_argv[] = {"p4fab-stats", "-c", "-n", "show"};
    char *unknown_argv[] = {"p4fab-stats", "--bad", "show"};
    static const char *const expected_labels[] = {
        "J10B", "J10A", "CPU/GEM2", "J10C/GEM1", "J10D/GEM0"
    };
    static const uint32_t expected_fabric_ids[] = {0, 1, 7, 2, 3};
    static const uint32_t expected_bases[] = {0x020, 0x040, 0x060, 0x080, 0x0a0};
    static const uint32_t display_slots[] = {1, 0, 3, 4, 2};
    static const char *const display_labels[] = {
        "J10A", "J10B", "J10C/GEM1", "J10D/GEM0", "CPU/GEM2"
    };
    static const char *const display_masks[] = {
        "0x001", "0x002", "0x004", "0x008", "0x100"
    };
    uint32_t p, i, pair;
    int result;

    expect(P4FAB_STATS_PORT_COUNT == 5, "port count must be five");
    expect(P4FAB_STATS_COUNTER_COUNT == 22, "counter count must be twenty-two");
    expect(P4FAB_STATS_CONTROL == 0x000 &&
           P4FAB_STATS_RECIRC_DROP_PACKETS_LOW == 0x008 &&
           P4FAB_STATS_RECIRC_DROP_PACKETS_HIGH == 0x00c &&
           P4FAB_STATS_DROP_PACKETS_LOW == 0x010 &&
           P4FAB_STATS_DROP_PACKETS_HIGH == 0x014 &&
           P4FAB_STATS_PORT_STRIDE == 0x020,
           "fixed statistics register ABI");
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++) {
        expect(strcmp(p4fab_stats_ports[p].label, expected_labels[p]) == 0,
               "port label mapping");
        expect(p4fab_stats_ports[p].slot == p, "statistics slot mapping");
        expect(p4fab_stats_ports[p].fabric_id == expected_fabric_ids[p],
               "fabric ID mapping");
        expect(p4fab_stats_ports[p].base == expected_bases[p],
               "port counter base mapping");
    }
    puts("PASS 1: five-port ABI, labels, fabric IDs, slots, and offsets");

    expect(p4fab_stats_parse(2, clear_argv, &request) == 0 &&
           request.action == P4FAB_STATS_CLEAR, "parse clear");
    expect(p4fab_stats_parse(2, show_argv, &request) == 0 &&
           request.action == P4FAB_STATS_SHOW && !request.clear_after_snapshot &&
           !request.no_snapshot, "parse show");
    expect(p4fab_stats_parse(3, clear_show_argv, &request) == 0 &&
           request.clear_after_snapshot, "parse -c show");
    expect(p4fab_stats_parse(3, no_snapshot_argv, &request) == 0 &&
           request.no_snapshot, "parse -n show");
    expect(p4fab_stats_parse(4, bad_argv, &request) != 0 &&
           p4fab_stats_parse(3, unknown_argv, &request) != 0,
           "reject conflicting and unknown options");
    puts("PASS 2: CLI accepts supported forms and rejects invalid options");

    request = (struct p4fab_stats_request){.action = P4FAB_STATS_CLEAR};
    text = execute_capture(&c, &request, &result);
    expect(result == 0 && c.write_count == 1 && c.write_values[0] == 2,
           "clear must write CONTROL=2 once");
    expect(c.read_count == 0, "clear must not read shadow counters");
    free(text);
    puts("PASS 3: clear writes CONTROL=2 without shadow reads");

    memset(&c, 0, sizeof(c));
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++)
        for (i = 0; i < 4; i++)
            set64(&c, P4FAB_STATS_PORT_BASE + p * P4FAB_STATS_PORT_STRIDE + i * 8,
                  (UINT64_C(0x100000000) * (p + 1)) + i + 1);
    set64(&c, P4FAB_STATS_DROP_PACKETS_LOW, UINT64_C(0xffffffffffffffff));
    set64(&c, P4FAB_STATS_RECIRC_DROP_PACKETS_LOW, UINT64_C(0x1234567890abcdef));
    request = (struct p4fab_stats_request){.action = P4FAB_STATS_SHOW};
    text = execute_capture(&c, &request, &result);
    expect(result == 0 && c.write_count == 1 && c.write_values[0] == 1,
           "show must write CONTROL=1 once");
    expect(c.event_count == 45 && c.events[0] == 'W',
           "show must commit SNAPSHOT before shadow reads");
    expect(c.read_count == 44, "show must read exactly 22 LOW/HIGH pairs");
    {
        char *cursor = text;
        for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++) {
            char heading[64];
            int written = snprintf(heading, sizeof(heading),
                                   "Port %s port_mask=%s\n",
                                   display_labels[p], display_masks[p]);
            char *heading_at;
            expect(written > 0 && (size_t)written < sizeof(heading),
                   "display heading formatting");
            heading_at = strstr(cursor, heading);
            expect(heading_at != NULL, "display heading and port mask");
            expect(strstr(heading_at, "fabric_id=") == NULL &&
                   strstr(heading_at, "Port 0") == NULL &&
                   strstr(heading_at, "Port 1") == NULL,
                   "legacy port number or fabric ID must not be displayed");
            cursor = heading_at + written;
            for (i = 0; i < 4; i++) {
                char value_text[64];
                uint64_t expected = (UINT64_C(0x100000000) *
                                     (display_slots[p] + 1)) + i + 1;
                int value_written = snprintf(value_text, sizeof(value_text),
                                             "  %-16s %" PRIu64 "\n",
                                             (const char *[]){
                                                 "ingress_packets", "ingress_bytes",
                                                 "egress_packets", "egress_bytes"
                                             }[i], expected);
                expect(value_written > 0 && (size_t)value_written < sizeof(value_text),
                       "counter output formatting");
                expect(strncmp(cursor, value_text, (size_t)value_written) == 0,
                       "display order and counter value mapping");
                cursor += value_written;
            }
        }
        expect(strcmp(cursor, "Global\n"
                              "  p4_drop_packets  18446744073709551615\n"
                              "  recirc_drop_packets 1311768467294899695\n") == 0,
               "global counters are the last, separate section");
    }
    expect(strstr(text, "18446744073709551615"),
           "64-bit reconstruction");
    pair = 0;
    for (p = 0; p < P4FAB_STATS_PORT_COUNT; p++)
        for (i = 0; i < P4FAB_STATS_COUNTERS_PER_PORT; i++, pair++) {
            expect(c.reads[pair * 2] == expected_bases[p] + i * 8,
                   "counter LOW offset/order");
            expect(c.reads[pair * 2 + 1] == expected_bases[p] + i * 8 + 4,
                   "counter HIGH offset/order");
        }
    expect(c.reads[40] == P4FAB_STATS_DROP_PACKETS_LOW &&
           c.reads[41] == P4FAB_STATS_DROP_PACKETS_HIGH,
           "global drop LOW/HIGH offsets");
    expect(c.reads[42] == P4FAB_STATS_RECIRC_DROP_PACKETS_LOW &&
           c.reads[43] == P4FAB_STATS_RECIRC_DROP_PACKETS_HIGH,
           "Recirc drop LOW/HIGH offsets");
    free(text);
    puts("PASS 4: show reads all 22 counters at exact offsets after SNAPSHOT");

    memset(&c, 0, sizeof(c));
    request = (struct p4fab_stats_request){.action = P4FAB_STATS_SHOW,
                                           .clear_after_snapshot = true};
    text = execute_capture(&c, &request, &result);
    expect(result == 0 && c.write_count == 1 && c.write_values[0] == 3 &&
           c.read_count == 44, "-c show semantics");
    expect(c.events[0] == 'W', "-c show command must precede shadow reads");
    free(text);
    puts("PASS 5: -c show writes CONTROL=3 before all shadow reads");

    memset(&c, 0, sizeof(c));
    request = (struct p4fab_stats_request){.action = P4FAB_STATS_SHOW,
                                           .no_snapshot = true};
    text = execute_capture(&c, &request, &result);
    expect(result == 0 && c.write_count == 0 && c.read_count == 44,
           "-n show must be read-only");
    free(text);
    puts("PASS 6: -n show reads all shadows without CONTROL write");

    {
        char *abi = NULL;
        size_t abi_size = 0;
        FILE *stream = open_memstream(&abi, &abi_size);
        expect(stream != NULL && p4fab_stats_write_abi(stream) == 0,
               "write ABI metadata");
        fclose(stream);
        expect(strstr(abi, "statistics_abi_version=five-port-v2\n") &&
               strstr(abi, "statistics_port_count=5\n") &&
               strstr(abi, "statistics_counter_count=22\n") &&
               strstr(abi, "statistics_recirc_drop_packets_offset=0x008\n") &&
               strstr(abi, "statistics_port_4=J10D/GEM0,4,3,0x0a0\n") &&
               strstr(abi, "statistics_source_identity="),
               "machine-readable ABI metadata");
        free(abi);
    }
    puts("PASS 7: machine-readable ABI is five-port and source-identified");

    puts("ALL TESTS PASS: 7/7");
    return EXIT_SUCCESS;
}
