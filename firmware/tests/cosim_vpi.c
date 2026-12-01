#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <vpi_user.h>

#include "../driver/spiflash.h"

extern int cosim_main(void);

typedef enum {
    COSIM_CMD_NONE  = 0,
    COSIM_CMD_READ  = 1,
    COSIM_CMD_WRITE = 2,
    COSIM_CMD_DONE  = 3
} cosim_cmd_t;

typedef struct {
    pthread_mutex_t mtx;
    pthread_cond_t  cv_to_ver;
    pthread_cond_t  cv_to_c;
    int             has_req;
    int             has_rsp;
    uint32_t        cmd;
    uint32_t        addr;
    uint32_t        wdata;
    uint32_t        rdata;
    uint32_t        spi_err_count;
    uint32_t        mmio_oob_count;
    int             worker_started;
} cosim_bridge_t;

static cosim_bridge_t g_bridge = {
    .mtx            = PTHREAD_MUTEX_INITIALIZER,
    .cv_to_ver      = PTHREAD_COND_INITIALIZER,
    .cv_to_c        = PTHREAD_COND_INITIALIZER,
    .has_req        = 0,
    .has_rsp        = 0,
    .cmd            = COSIM_CMD_NONE,
    .addr           = 0u,
    .wdata          = 0u,
    .rdata          = 0u,
    .spi_err_count  = 0u,
    .mmio_oob_count = 0u,
    .worker_started = 0
};

static uint32_t cosim_transact(uint32_t cmd, uint32_t addr, uint32_t wdata)
{
    uint32_t rdata;

    pthread_mutex_lock(&g_bridge.mtx);
    g_bridge.cmd     = cmd;
    g_bridge.addr    = addr;
    g_bridge.wdata   = wdata;
    g_bridge.has_rsp = 0;
    g_bridge.has_req = 1;
    pthread_cond_signal(&g_bridge.cv_to_ver);

    while (!g_bridge.has_rsp) {
        pthread_cond_wait(&g_bridge.cv_to_c, &g_bridge.mtx);
    }
    rdata = g_bridge.rdata;
    pthread_mutex_unlock(&g_bridge.mtx);

    return rdata;
}

void spiflash_mmio_write32(uint32_t addr, uint32_t val)
{
    if ((addr & 0xFFFF0000u) != SPIFLASH_BASE) {
        pthread_mutex_lock(&g_bridge.mtx);
        g_bridge.mmio_oob_count++;
        pthread_mutex_unlock(&g_bridge.mtx);
        return;
    }
    (void)cosim_transact(COSIM_CMD_WRITE, addr & 0xFFFFu, val);
}

uint32_t spiflash_mmio_read32(uint32_t addr)
{
    if ((addr & 0xFFFF0000u) != SPIFLASH_BASE) {
        pthread_mutex_lock(&g_bridge.mtx);
        g_bridge.mmio_oob_count++;
        pthread_mutex_unlock(&g_bridge.mtx);
        return 0u;
    }
    return cosim_transact(COSIM_CMD_READ, addr & 0xFFFFu, 0u);
}

uint32_t cosim_get_spi_err_count(void)
{
    uint32_t err;
    pthread_mutex_lock(&g_bridge.mtx);
    err = g_bridge.spi_err_count;
    pthread_mutex_unlock(&g_bridge.mtx);
    return err;
}

uint32_t cosim_get_mmio_oob_count(void)
{
    uint32_t oob;
    pthread_mutex_lock(&g_bridge.mtx);
    oob = g_bridge.mmio_oob_count;
    pthread_mutex_unlock(&g_bridge.mtx);
    return oob;
}

static void *cosim_worker_thread(void *arg)
{
    int fails;
    (void)arg;

    fails = cosim_main();
    (void)cosim_transact(COSIM_CMD_DONE, 0u, (uint32_t)fails);
    return NULL;
}

static uint32_t vpi_get_u32(vpiHandle h)
{
    s_vpi_value val;
    val.format = vpiIntVal;
    vpi_get_value(h, &val);
    return (uint32_t)val.value.integer;
}

static void vpi_set_u32(vpiHandle h, uint32_t x)
{
    s_vpi_value val;
    val.format = vpiIntVal;
    val.value.integer = (PLI_INT32)x;
    vpi_put_value(h, &val, NULL, vpiNoDelay);
}

static PLI_INT32 cosim_init_calltf(PLI_BYTE8 *user_data)
{
    pthread_t tid;
    pthread_attr_t attr;
    int rc;
    (void)user_data;

    pthread_mutex_lock(&g_bridge.mtx);
    if (!g_bridge.worker_started) {
        g_bridge.worker_started = 1;
        pthread_attr_init(&attr);
        pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
        rc = pthread_create(&tid, &attr, cosim_worker_thread, NULL);
        pthread_attr_destroy(&attr);
        if (rc != 0) {
            vpi_printf("ERROR: cosim_vpi failed to spawn worker thread (%d)\n", rc);
        }
    }
    pthread_mutex_unlock(&g_bridge.mtx);
    return 0;
}

static PLI_INT32 cosim_wait_req_calltf(PLI_BYTE8 *user_data)
{
    vpiHandle sys;
    vpiHandle iter;
    vpiHandle h;
    vpiHandle args[3];
    int idx = 0;
    (void)user_data;

    sys = vpi_handle(vpiSysTfCall, NULL);
    iter = vpi_iterate(vpiArgument, sys);
    if (iter != NULL) {
        while ((h = vpi_scan(iter)) != NULL) {
            if (idx < 3) {
                args[idx] = h;
            }
            idx++;
        }
    }
    if (idx != 3) {
        vpi_printf("ERROR: $cosim_wait_req expects 3 arguments, got %d\n", idx);
        return 0;
    }

    pthread_mutex_lock(&g_bridge.mtx);
    while (!g_bridge.has_req) {
        pthread_cond_wait(&g_bridge.cv_to_ver, &g_bridge.mtx);
    }
    vpi_set_u32(args[0], g_bridge.cmd);
    vpi_set_u32(args[1], g_bridge.addr);
    vpi_set_u32(args[2], g_bridge.wdata);
    g_bridge.has_req = 0;
    pthread_mutex_unlock(&g_bridge.mtx);

    return 0;
}

static PLI_INT32 cosim_ack_calltf(PLI_BYTE8 *user_data)
{
    vpiHandle sys;
    vpiHandle iter;
    vpiHandle h;
    vpiHandle args[2];
    int idx = 0;
    uint32_t rdata;
    uint32_t spi_err;
    (void)user_data;

    sys = vpi_handle(vpiSysTfCall, NULL);
    iter = vpi_iterate(vpiArgument, sys);
    if (iter != NULL) {
        while ((h = vpi_scan(iter)) != NULL) {
            if (idx < 2) {
                args[idx] = h;
            }
            idx++;
        }
    }
    if (idx != 2) {
        vpi_printf("ERROR: $cosim_ack expects 2 arguments, got %d\n", idx);
        return 0;
    }

    rdata   = vpi_get_u32(args[0]);
    spi_err = vpi_get_u32(args[1]);

    pthread_mutex_lock(&g_bridge.mtx);
    g_bridge.rdata         = rdata;
    g_bridge.spi_err_count = spi_err;
    g_bridge.has_rsp       = 1;
    pthread_cond_signal(&g_bridge.cv_to_c);
    pthread_mutex_unlock(&g_bridge.mtx);

    return 0;
}

static void cosim_register(void)
{
    s_vpi_systf_data tf;

    tf.type      = vpiSysTask;
    tf.sysfunctype = 0;
    tf.tfname    = "$cosim_init";
    tf.calltf    = cosim_init_calltf;
    tf.compiletf = NULL;
    tf.sizetf    = NULL;
    tf.user_data = NULL;
    vpi_register_systf(&tf);

    tf.tfname    = "$cosim_wait_req";
    tf.calltf    = cosim_wait_req_calltf;
    vpi_register_systf(&tf);

    tf.tfname    = "$cosim_ack";
    tf.calltf    = cosim_ack_calltf;
    vpi_register_systf(&tf);
}

void (*vlog_startup_routines[])(void) = {
    cosim_register,
    NULL
};
