#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/types.h>
#include <unistd.h>
#include "platform_config.h"
#include "stats_core.h"

struct mmap_context {
    int fd;
    void *mapping;
    size_t mapping_size;
    size_t page_offset;
    volatile uint8_t *registers;
};

static bool valid_word(uint32_t offset)
{
    return !(offset & 3u) && P4FAB_STATS_PLATFORM_APERTURE >= 4 &&
           (uint64_t)offset <= P4FAB_STATS_PLATFORM_APERTURE - 4;
}

static bool mmio_read32(void *opaque, uint32_t offset, uint32_t *value)
{
    struct mmap_context *context = opaque;
    if (!context || !value || !valid_word(offset)) {
        fprintf(stderr, "MMIO read outside statistics aperture: 0x%08" PRIx32 "\n",
                offset);
        return false;
    }
    *value = *(volatile const uint32_t *)(context->registers + offset);
    __sync_synchronize();
    return true;
}

static bool mmio_write32(void *opaque, uint32_t offset, uint32_t value)
{
    struct mmap_context *context = opaque;
    uint32_t completion;
    if (!context || !valid_word(offset)) {
        fprintf(stderr, "MMIO write outside statistics aperture: 0x%08" PRIx32 "\n",
                offset);
        return false;
    }
    *(volatile uint32_t *)(context->registers + offset) = value;
    __sync_synchronize();
    /* A following read completes after the AXI write response; CONTROL reads zero. */
    completion = *(volatile const uint32_t *)(context->registers + P4FAB_STATS_CONTROL);
    (void)completion;
    __sync_synchronize();
    return true;
}

static bool open_mapping(struct mmap_context *context)
{
    long page_size = sysconf(_SC_PAGESIZE);
    uint64_t page_mask, page_base, needed, rounded;

    if (!context || page_size <= 0 || ((uint64_t)page_size & (page_size - 1))) {
        fprintf(stderr, "invalid host page size\n");
        return false;
    }
    page_mask = (uint64_t)page_size - 1;
    page_base = P4FAB_STATS_PHYS_BASE & ~page_mask;
    context->page_offset = (size_t)(P4FAB_STATS_PHYS_BASE - page_base);
    if (P4FAB_STATS_PLATFORM_APERTURE == 0 ||
        P4FAB_STATS_PLATFORM_APERTURE > SIZE_MAX - context->page_offset) {
        fprintf(stderr, "invalid statistics aperture\n");
        return false;
    }
    needed = context->page_offset + P4FAB_STATS_PLATFORM_APERTURE;
    rounded = (needed + page_mask) & ~page_mask;
    if (rounded > SIZE_MAX || page_base > (uint64_t)INT64_MAX) {
        fprintf(stderr, "statistics mapping is not representable\n");
        return false;
    }
    context->mapping_size = (size_t)rounded;
    context->fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (context->fd < 0) {
        fprintf(stderr, "open /dev/mem: %s\n", strerror(errno));
        return false;
    }
    context->mapping = mmap(NULL, context->mapping_size, PROT_READ | PROT_WRITE,
                            MAP_SHARED, context->fd, (off_t)page_base);
    if (context->mapping == MAP_FAILED) {
        fprintf(stderr, "mmap statistics 0x%08" PRIx64 ": %s\n",
                (uint64_t)P4FAB_STATS_PHYS_BASE, strerror(errno));
        return false;
    }
    context->registers = (volatile uint8_t *)context->mapping + context->page_offset;
    return true;
}

int main(int argc, char **argv)
{
    struct p4fab_stats_request request;
    struct mmap_context context = {.fd = -1, .mapping = MAP_FAILED};
    struct p4fab_stats_io io = {
        .context = &context,
        .read32 = mmio_read32,
        .write32 = mmio_write32,
    };
    int result = EXIT_FAILURE;

    if (argc == 2 && strcmp(argv[1], "--help") == 0) {
        p4fab_stats_usage(stdout, argv[0]);
        printf("statistics MMIO: base=0x%08" PRIx64 " aperture=0x%" PRIx64 "\n",
               (uint64_t)P4FAB_STATS_PHYS_BASE,
               (uint64_t)P4FAB_STATS_PLATFORM_APERTURE);
        return EXIT_SUCCESS;
    }
    if (argc == 2 && strcmp(argv[1], "--abi") == 0)
        return p4fab_stats_write_abi(stdout) == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
    if (p4fab_stats_parse(argc, argv, &request) != 0) {
        p4fab_stats_usage(stderr, argv[0]);
        return 2;
    }
    if (!open_mapping(&context)) goto out;
    if (p4fab_stats_execute(&request, &io, stdout) == 0) result = EXIT_SUCCESS;
out:
    if (context.mapping != MAP_FAILED)
        munmap(context.mapping, context.mapping_size);
    if (context.fd >= 0) close(context.fd);
    return result;
}
