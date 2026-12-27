#include <libproc.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

enum { MOST = 256 };
struct seen { pid_t pid; uint64_t began, cpu; };

/// Whether a file under `home` is open in the process. Apple runs each Linux machine in a process of its own, with the machine's disk open.
static bool holds(pid_t pid, const char *home) {
    struct proc_fdinfo open[256];
    int size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, open, sizeof open);
    for (int i = 0; i < size / (int)sizeof *open; i++) {
        struct vnode_fdinfowithpath file;
        if (open[i].proc_fdtype != PROX_FDTYPE_VNODE) continue;
        if (proc_pidfdinfo(pid, open[i].proc_fd, PROC_PIDFDVNODEPATHINFO, &file, sizeof file) < (int)sizeof file) continue;
        if (strncmp(file.pvip.vip_path, home, strlen(home)) == 0) return true;
    }
    return false;
}

/// Adds up Stoker's processes: the nanoseconds of CPU they have used since the first call, and the bytes of memory they have now.
void stoker_usage(const char *home_bytes, size_t home_length, uint64_t *sums, size_t count) {
    static struct seen last[MOST];
    static int known;
    static uint64_t used;
    if (count < 4) return;

    char folder[PROC_PIDPATHINFO_MAXSIZE], given[1024], home[PATH_MAX];
    snprintf(given, sizeof given, "%.*s", (int)home_length, home_bytes);
    if (!realpath(given, home)) return;
    if (proc_pidpath(getpid(), folder, sizeof folder) <= 0) return;
    char *app = strstr(folder, ".app/");
    if (app) app[5] = 0;

    static pid_t all[16384];
    int pids = proc_listallpids(all, sizeof all);
    struct seen now[MOST];
    int found = 0;
    uint64_t memory = 0;
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    for (int i = 0; i < pids && found < MOST; i++) {
        char path[PROC_PIDPATHINFO_MAXSIZE];
        if (proc_pidpath(all[i], path, sizeof path) <= 0) continue;
        bool machine = strstr(path, "Virtualization.VirtualMachine") != NULL;
        if (!machine && strncmp(path, folder, strlen(folder)) != 0) continue;
        struct rusage_info_v4 use;
        if (proc_pid_rusage(all[i], RUSAGE_INFO_V4, (rusage_info_t *)&use) != 0) continue;
        struct seen *had = NULL;
        for (int j = 0; j < known; j++) if (last[j].pid == all[i] && last[j].began == use.ri_proc_start_abstime) had = &last[j];
        if (machine && !had && !holds(all[i], home)) continue;
        uint64_t cpu = use.ri_user_time + use.ri_system_time;
        // What a process used before it was first seen counts too, except on the first look of all.
        if (had) used += cpu - had->cpu; else if (known) used += cpu;
        memory += use.ri_phys_footprint;
        now[found++] = (struct seen){all[i], use.ri_proc_start_abstime, cpu};
    }
    memcpy(last, now, sizeof(struct seen) * found);
    known = found;

    uint32_t cpus = 0;
    uint64_t bytes = 0;
    size_t size = sizeof cpus;
    sysctlbyname("hw.logicalcpu", &cpus, &size, NULL, 0);
    size = sizeof bytes;
    sysctlbyname("hw.memsize", &bytes, &size, NULL, 0);
    sums[0] = used * base.numer / base.denom;
    sums[1] = memory;
    sums[2] = cpus;
    sums[3] = bytes;
}
