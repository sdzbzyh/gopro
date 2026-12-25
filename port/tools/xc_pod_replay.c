/*
 * xc_pod_replay.c — replay ONE stubes_main-style node ioctl POD against
 * /dev/vixs/xcodedrv, for on-device ABI verification (experiments E6/E7
 * in analysis/docs/实机验证手册-2026-12-25.md).
 *
 * Background (static findings, ABI doc §30.2/§32.3/§33.1):
 *   CVixs node classes never call CVixsDevice::open; they call
 *   CVixsDevice::ioctl(POD*) where POD is a stack struct:
 *     +0x00 token (lib-internal pool ptr 0x663F00 in stubes; 0 here)
 *     +0x04 key object pointer ([node+0x10]; NULL here => key lookup
 *            in the tracker will miss — that is the point of the probe)
 *     +0x08 = -1001 (0xFFFFFC17 sentinel, forwarded to keyobj vt[3])
 *     +0x0C = 2
 *     +0x10 = 0 (byte)
 *     +0x14 = op enum {1,2,3,9,10,20} (base vt[2/4/3/7/8] + ctor=20)
 *     +0x18/+0x1C = argA/argB
 *   The userspace ioctl request word fed to the kernel is the packed
 *   {cmd<<16|sub} produced by the ioctl translator fill step inside
 *   stubes; the raw numbers are NOT fully mapped yet. Kernel dmesg
 *   lines show internal cmd values (0x29 / 0x34 / 0x3b = 59 =
 *   sbuf_get_read). Therefore the cmd word is a REQUIRED argument
 *   here — this tool never guesses it.
 *
 * Safety: `openclose` and the default mode are read-only. The `replay`
 * mode requires XC_REPLAY_UNLOCK=1 and a 5 s alarm per call; run it
 * only with the engine idle, a serial console attached, and after
 * `xc6_probe health` (or ref_health_check.sh) reports HEALTH OK.
 * A dead ioctl can spin the xcdrv lock (dmesg evidence) — Ctrl-C the
 * tool, then follow the driver-repair path; do NOT kill stubes_main.
 *
 * Build (on x86_64 dev host):
 *   arm-linux-gnueabihf-gcc -O2 -Wall -o xc_pod_replay xc_pod_replay.c
 * Usage:
 *   xc_pod_replay openclose
 *   XC_REPLAY_UNLOCK=1 xc_pod_replay replay <cmd_hex> [op] [argA] [argB]
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <signal.h>

static const char *DEVPATH = "/dev/vixs/xcodedrv";

struct pod {
    void *token;      /* +0x00 */
    void *keyobj;     /* +0x04 */
    int32_t f8;       /* +0x08 = -1001 */
    int32_t fC;       /* +0x0C = 2 */
    uint8_t byte10;   /* +0x10 */
    uint8_t pad[3];
    int32_t op14;     /* +0x14 */
    int32_t argA;     /* +0x18 */
    int32_t argB;     /* +0x1C */
    uint32_t tail[4]; /* +0x20..0x2F zero padding */
};

static void hexdump(const char *label, const void *buf, size_t len)
{
    const uint8_t *p = buf;
    printf("%s:\n", label);
    for (size_t i = 0; i < len; i += 16) {
        printf("  +%02zx:", i);
        for (size_t j = 0; j < 16 && i + j < len; j++)
            printf(" %02x", p[i + j]);
        printf("\n");
    }
}

static int do_openclose(void)
{
    int ok = 0, fail = 0;
    for (int i = 0; i < 5; i++) {
        int fd = open(DEVPATH, O_RDWR | O_NONBLOCK);
        if (fd < 0) {
            printf("[openclose] #%d FAILED errno=%d (%s)%s\n", i + 1, errno,
                   strerror(errno),
                   errno == EPERM ? "  <- driver probe dead (order-8 Oops), run ref_driver_repair.sh" : "");
            fail++;
        } else {
            printf("[openclose] #%d OK fd=%d\n", i + 1, fd);
            close(fd);
            ok++;
        }
    }
    printf("[openclose] result: %d ok / %d fail\n", ok, fail);
    return fail ? 1 : 0;
}

static void on_alarm(int sig) { (void)sig; _exit(124); }

static int do_replay(const char *cmd_s, const char *op_s,
                     const char *a_s, const char *b_s)
{
    if (!getenv("XC_REPLAY_UNLOCK")) {
        printf("[replay] refused: set XC_REPLAY_UNLOCK=1 "
               "(raw ioctl can hang the engine spinlock; serial console required)\n");
        return 2;
    }
    unsigned long cmd = strtoul(cmd_s, NULL, 0);
    struct pod p;
    memset(&p, 0, sizeof(p));
    p.f8 = -1001;
    p.fC = 2;
    p.op14 = op_s ? (int32_t)strtol(op_s, NULL, 0) : 2;
    p.argA = a_s ? (int32_t)strtol(a_s, NULL, 0) : 0;
    p.argB = b_s ? (int32_t)strtol(b_s, NULL, 0) : 0;

    int fd = open(DEVPATH, O_RDWR);
    if (fd < 0) {
        printf("[replay] open(%s) FAILED: %s\n", DEVPATH, strerror(errno));
        return 1;
    }
    printf("[replay] cmd=0x%lx op=%d argA=%d argB=%d\n",
           cmd, p.op14, p.argA, p.argB);
    hexdump("  pod-before", &p, sizeof(p));
    signal(SIGALRM, on_alarm);
    alarm(5);
    errno = 0;
    int r = ioctl(fd, cmd, &p);
    int e = errno;
    alarm(0);
    printf("[replay] ioctl ret=%d errno=%d (%s)\n", r, e, strerror(e));
    hexdump("  pod-after ", &p, sizeof(p));
    close(fd);
    return r < 0 ? 1 : 0;
}

int main(int argc, char **argv)
{
    if (argc >= 2 && !strcmp(argv[1], "replay")) {
        if (argc < 3) {
            fprintf(stderr,
                "usage: %s replay <cmd_hex> [op] [argA] [argB]\n"
                "  cmd word is required (packed {cmd<<16|sub} inside stubes,\n"
                "  not yet mapped; dmesg internal cmds: 0x29 0x34 0x3b)\n", argv[0]);
            return 64;
        }
        return do_replay(argv[2], argc > 3 ? argv[3] : NULL,
                         argc > 4 ? argv[4] : NULL, argc > 5 ? argv[5] : NULL);
    }
    if (argc >= 2 && strcmp(argv[1], "openclose")) {
        fprintf(stderr, "usage: %s [openclose|replay <cmd_hex> [op] [argA] [argB]]\n", argv[0]);
        return 64;
    }
    return do_openclose();
}
