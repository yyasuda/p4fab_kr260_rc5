#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "table_common.h"

typedef struct {
    int fd;
    volatile uint8_t *map;
    uint64_t size;
    unsigned reads, writes, errors, rejected;
} PlatformCtx;

static bool valid_word(PlatformCtx *ctx, XilVitisNetP4AddressType address)
{
    uint64_t a = (uint64_t)address;
    return ctx && !(a & 3) && ctx->size >= 4 && a <= ctx->size - 4;
}

static XilVitisNetP4ReturnType read32(XilVitisNetP4EnvIf *env,
    XilVitisNetP4AddressType address, uint32_t *value)
{
    PlatformCtx *ctx = env ? (PlatformCtx *)env->UserCtx : NULL;
    if (!value || !valid_word(ctx, address)) {
        if (ctx) { ctx->errors++; ctx->rejected++; }
        fprintf(stderr, "MMIO READ REJECTED offset=0x%" PRIxPTR "\n",
                (uintptr_t)address);
        return XIL_VITIS_NET_P4_GENERAL_ERR_INTERNAL_ASSERTION;
    }
    *value = *(volatile const uint32_t *)(ctx->map + (uintptr_t)address);
    __sync_synchronize();
    ctx->reads++;
    printf("MMIO READ  local=0x%04" PRIxPTR " physical=0x%08" PRIx64
           " value=0x%08" PRIx32 "\n", (uintptr_t)address,
           P4FAB_VNP4_PHYS_BASE + (uint64_t)address, *value);
    return XIL_VITIS_NET_P4_SUCCESS;
}

static XilVitisNetP4ReturnType write32(XilVitisNetP4EnvIf *env,
    XilVitisNetP4AddressType address, uint32_t value)
{
    PlatformCtx *ctx = env ? (PlatformCtx *)env->UserCtx : NULL;
    if (!valid_word(ctx, address)) {
        if (ctx) { ctx->errors++; ctx->rejected++; }
        fprintf(stderr, "MMIO WRITE REJECTED offset=0x%" PRIxPTR
                " value=0x%08" PRIx32 "\n", (uintptr_t)address, value);
        return XIL_VITIS_NET_P4_GENERAL_ERR_INTERNAL_ASSERTION;
    }
    *(volatile uint32_t *)(ctx->map + (uintptr_t)address) = value;
    __sync_synchronize();
    ctx->writes++;
    printf("MMIO WRITE local=0x%04" PRIxPTR " physical=0x%08" PRIx64
           " value=0x%08" PRIx32 "\n", (uintptr_t)address,
           P4FAB_VNP4_PHYS_BASE + (uint64_t)address, value);
    return XIL_VITIS_NET_P4_SUCCESS;
}

static XilVitisNetP4ReturnType log_message(XilVitisNetP4EnvIf *env,
                                            const char *message)
{
    (void)env;
    if (message) fputs(message, stderr);
    return XIL_VITIS_NET_P4_SUCCESS;
}

int main(void)
{
    XilVitisNetP4TargetConfig *config = &P4FAB_TARGET_CONFIG_SYMBOL;
    PlatformCtx platform = {.fd = -1, .map = MAP_FAILED,
                            .size = P4FAB_VNP4_GENERATED_APERTURE};
    XilVitisNetP4EnvIf env = {0};
    XilVitisNetP4TargetCtx target = {0};
    XilVitisNetP4ReturnType result;
    bool initialized = false;
    uint32_t i, api_failures = 0;
    int rc = EXIT_FAILURE;

    printf("Table count: %" PRIu32 "\n", config->TableListSize);
    if (!p4fab_validate_address_map(config)) goto out;
    if (!config->TableListSize) {
        puts("Nothing to reset.");
        return EXIT_SUCCESS;
    }
    platform.fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (platform.fd < 0) {
        fprintf(stderr, "open /dev/mem: %s\n", strerror(errno));
        goto out;
    }
    platform.map = mmap(NULL, platform.size, PROT_READ | PROT_WRITE, MAP_SHARED,
                        platform.fd, (off_t)P4FAB_VNP4_PHYS_BASE);
    if (platform.map == MAP_FAILED) {
        fprintf(stderr, "mmap: %s\n", strerror(errno));
        goto out;
    }
    env.UserCtx = &platform;
    env.WordRead32 = read32;
    env.WordWrite32 = write32;
    env.LogError = log_message;
    env.LogInfo = log_message;
    env.DebugFlags = XIL_VITIS_NET_P4_DEBUG_NONE;
    result = XilVitisNetP4TargetInit(&target, &env, config);
    if (result != XIL_VITIS_NET_P4_SUCCESS) {
        fprintf(stderr, "TargetInit: FAIL (%d)\n", result);
        goto out;
    }
    initialized = true;
    puts("TargetInit: PASS");
    for (i = 0; i < config->TableListSize; i++) {
        XilVitisNetP4TableCtx *table = NULL;
        const char *name = config->TableListPtr[i]->NameStringPtr;
        printf("RESET table[%" PRIu32 "] %s\n", i, name);
        result = XilVitisNetP4TargetGetTableByName(&target, (char *)name, &table);
        if (result == XIL_VITIS_NET_P4_SUCCESS)
            result = XilVitisNetP4TableReset(table);
        if (result != XIL_VITIS_NET_P4_SUCCESS) {
            fprintf(stderr, "RESET table[%" PRIu32 "] %s: API FAIL (%d)\n",
                    i, name, result);
            api_failures++;
        } else {
            printf("RESET table[%" PRIu32 "] %s: API PASS\n", i, name);
        }
    }
    rc = (api_failures == 0 && !platform.errors && !platform.rejected)
             ? EXIT_SUCCESS : EXIT_FAILURE;
out:
    if (initialized) {
        result = XilVitisNetP4TargetExit(&target);
        if (result != XIL_VITIS_NET_P4_SUCCESS) {
            fprintf(stderr, "TargetExit: FAIL (%d)\n", result);
            rc = EXIT_FAILURE;
        } else puts("TargetExit: PASS");
    }
    printf("MMIO summary: reads=%u writes=%u errors=%u rejected=%u\n",
           platform.reads, platform.writes, platform.errors, platform.rejected);
    if (platform.errors || platform.rejected) rc = EXIT_FAILURE;
    if (platform.map != MAP_FAILED) munmap((void *)platform.map, platform.size);
    if (platform.fd >= 0) close(platform.fd);
    return rc;
}
