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

/* RC2 release validation only: l2_fwd test entry, not a general table CLI. */
static uint8_t test_key[6] = {0x02, 0x05, 0x02, 0x00, 0x00, 0x01};
static uint8_t test_params[2] = {0x00, 0x00}; /* P4 port 0 / J10B */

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
        return XIL_VITIS_NET_P4_GENERAL_ERR_INTERNAL_ASSERTION;
    }
    *value = *(volatile const uint32_t *)(ctx->map + (uintptr_t)address);
    __sync_synchronize();
    ctx->reads++;
    return XIL_VITIS_NET_P4_SUCCESS;
}

static XilVitisNetP4ReturnType write32(XilVitisNetP4EnvIf *env,
    XilVitisNetP4AddressType address, uint32_t value)
{
    PlatformCtx *ctx = env ? (PlatformCtx *)env->UserCtx : NULL;
    if (!valid_word(ctx, address)) {
        if (ctx) { ctx->errors++; ctx->rejected++; }
        return XIL_VITIS_NET_P4_GENERAL_ERR_INTERNAL_ASSERTION;
    }
    *(volatile uint32_t *)(ctx->map + (uintptr_t)address) = value;
    __sync_synchronize();
    ctx->writes++;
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
    XilVitisNetP4TableCtx *table = NULL;
    XilVitisNetP4ReturnType result;
    uint8_t read_params[2] = {0};
    uint32_t action_id = UINT32_MAX, read_action_id = UINT32_MAX;
    bool initialized = false, inserted = false;
    int rc = EXIT_FAILURE;

    if (!p4fab_validate_address_map(config)) goto out;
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
    if (result != XIL_VITIS_NET_P4_SUCCESS) goto api_fail;
    initialized = true;
    result = XilVitisNetP4TargetGetTableByName(&target, "l2_fwd", &table);
    if (result != XIL_VITIS_NET_P4_SUCCESS) goto api_fail;
    result = XilVitisNetP4TableGetActionId(table, "set_egress_port", &action_id);
    if (result != XIL_VITIS_NET_P4_SUCCESS || action_id != 0) goto api_fail;

    result = XilVitisNetP4TableInsert(table, test_key, NULL, 0,
                                      action_id, test_params);
    if (result != XIL_VITIS_NET_P4_SUCCESS) goto api_fail;
    inserted = true;
    puts("INSERT l2_fwd 02:05:02:00:00:01 -> port 0: PASS");

    result = XilVitisNetP4TableGetByKey(table, test_key, NULL, NULL,
                                        &read_action_id, read_params);
    if (result != XIL_VITIS_NET_P4_SUCCESS || read_action_id != action_id ||
        memcmp(read_params, test_params, sizeof(test_params))) goto api_fail;
    puts("GET_BY_KEY action=set_egress_port port=0: PASS");

    result = XilVitisNetP4TableDelete(table, test_key, NULL);
    if (result != XIL_VITIS_NET_P4_SUCCESS) goto api_fail;
    inserted = false;
    puts("DELETE l2_fwd 02:05:02:00:00:01: PASS");
    rc = platform.errors || platform.rejected ? EXIT_FAILURE : EXIT_SUCCESS;
    goto out;

api_fail:
    fprintf(stderr, "RC2 generated table API test failed (%d)\n", result);
    if (inserted)
        (void)XilVitisNetP4TableDelete(table, test_key, NULL);
out:
    if (initialized &&
        XilVitisNetP4TargetExit(&target) != XIL_VITIS_NET_P4_SUCCESS)
        rc = EXIT_FAILURE;
    printf("MMIO summary: reads=%u writes=%u errors=%u rejected=%u\n",
           platform.reads, platform.writes, platform.errors, platform.rejected);
    if (platform.map != MAP_FAILED) munmap((void *)platform.map, platform.size);
    if (platform.fd >= 0) close(platform.fd);
    return rc;
}
