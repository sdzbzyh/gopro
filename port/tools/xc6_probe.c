/*
 * xc6_probe.c — ViXS XCode 6406 (xcodedrv) on-device ioctl probe.
 *
 * Purpose: real-machine verification of the stubes_main ABI findings
 * (see analysis/docs/ABI逆向进展-2026-12-25.md §29-33 and
 *  analysis/docs/节点管线与流图-2026-12-25.md).
 *
 * Modes:
 *   xc6_probe health            (default, read-only, safe)
 *     - /proc/devices major lookup, node presence, open() test
 *   XC6_PROBE_UNLOCK=1 xc6_probe ioctl [cmd_hex ...]
 *     - issue raw ioctl(fd, cmd, &pod) for each cmd (default set:
 *       0x29 0x34 0x3b) with a 5 s alarm guard per call, hexdump the
 *       POD replica before/after. WARNING: the XCode engine can spin
 *       on dead ioctls (evidence: cmd=0x3b long waits in dmesg).
 *       Run only with the engine idle; keep a serial console attached.
 *
 * Build (on x86_64 dev host):
 *   arm-linux-gnueabihf-gcc -O2 -Wall -o xc6_probe xc6_probe.c
 *   (or native gcc on the device if a toolchain is ever present)
 *
 * POD replica layout (from stubes_main node call sites, §30.2):
 *   +0x00 token (userspace-lib internal; 0 here)
 *   +0x04 key object pointer ([node+0x10]; NULL here)
 *   +0x08 = -1001 (0xFFFFFC17, node-side constant)
 *   +0x0C = 2
 *   +0x10 = 0 (byte flag)
 *   +0x14 = op enum (2 = base-vt[4] shape)
 *   +0x18/+0x1C = 0 (argA/argB)
 * The raw syscall cmd semantics (EVcxappCmd family) are NOT fully
 * mapped; this tool is a discovery aid, not a production driver.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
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
    uint32_t tail[4]; /* +0x20..0x2F zero padding to 0x30 */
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

static int find_major(void)
{
    FILE *f = fopen("/proc/devices", "r");
    if (!f) return -1;
    char line[256];
    int maj = -1;
    while (fgets(line, sizeof(line), f)) {
        int m; char name[128];
        if (sscanf(line, "%d %127s", &m, name) == 2 &&
            strstr(name, "xcodedrv")) { maj = m; break; }
    }
    fclose(f);
    return maj;
}

static int do_health(void)
{
    int rc = 0;
    int maj = find_major();
    struct stat st;
    /* E6-0 (2026-12-26): on stock the /proc/devices name lookup misses
     * (registered name is not "xcodedrv") while the node exists with
     * major 120 — node stat is ground truth, fall back to it. */
    const char *via = "registered";
    if (maj < 0 && stat(DEVPATH, &st) == 0) {
        maj = (int)(st.st_rdev >> 8);
        via = "via node stat (procfs name lookup missed)";
    }
    printf("[health] xcodedrv major=%d (%s)\n", maj,
           maj >= 0 ? via : "NOT REGISTERED");
    if (maj < 0) rc = 1;

    const char *nodes[] = {"/dev/vixs/xcodedrv", "/dev/vixs/xcodedrv2",
                           "/dev/vixs/xcodeio", "/dev/vixs/xcodevideo",
                           "/dev/vixs/xcodeaud", NULL};
    for (int i = 0; nodes[i]; i++) {
        if (stat(nodes[i], &st) == 0)
            printf("[health] node %-24s major=%ld minor=%ld\n",
                   nodes[i], (long)(st.st_rdev >> 8), (long)(st.st_rdev & 0xff));
        else
            printf("[health] node %-24s MISSING (%s)\n", nodes[i], strerror(errno));
    }

    int fd = open(DEVPATH, O_RDWR | O_NONBLOCK);
    if (fd < 0) {
        printf("[health] open(%s) FAILED: %s (EPERM=driver probe dead, see dmesg Oops/order-8)\n",
               DEVPATH, strerror(errno));
        rc = 1;
    } else {
        printf("[health] open(%s) OK fd=%d\n", DEVPATH, fd);
        close(fd);
    }
    return rc;
}

static void on_alarm(int sig) { (void)sig; _exit(124); }

static int do_ioctl(int argc, char **argv)
{
    if (!getenv("XC6_PROBE_UNLOCK")) {
        printf("[ioctl] refused: set XC6_PROBE_UNLOCK=1 (raw ioctls can hang the engine spinlock)\n");
        return 2;
    }
    unsigned long cmds[16]; int n = 0;
    if (argc > 0) {
        for (int i = 0; i < argc && n < 16; i++)
            cmds[n++] = strtoul(argv[i], NULL, 0);
    } else {
        cmds[n++] = 0x29; cmds[n++] = 0x34; cmds[n++] = 0x3b;
    }
    int fd = open(DEVPATH, O_RDWR);
    if (fd < 0) { printf("[ioctl] open failed: %s\n", strerror(errno)); return 1; }

    signal(SIGALRM, on_alarm);
    for (int i = 0; i < n; i++) {
        struct pod p;
        memset(&p, 0, sizeof(p));
        p.f8 = -1001; p.fC = 2; p.op14 = 2;
        printf("[ioctl] cmd=0x%lx\n", cmds[i]);
        hexdump("  pod-before", &p, sizeof(p));
        alarm(5);
        int r = ioctl(fd, cmds[i], &p);
        alarm(0);
        printf("[ioctl] cmd=0x%lx ret=%d errno=%d (%s)\n",
               cmds[i], r, errno, strerror(errno));
        hexdump("  pod-after ", &p, sizeof(p));
        fflush(stdout);
    }
    close(fd);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2 || !strcmp(argv[1], "health")) return do_health();
    if (!strcmp(argv[1], "ioctl")) return do_ioctl(argc - 2, argv + 2);
    fprintf(stderr, "usage: %s [health|ioctl [cmd_hex...]]\n", argv[0]);
    return 64;
}
