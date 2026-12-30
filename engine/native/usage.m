#include <libproc.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

enum { MOST = 256 };
struct seen { pid_t pid; uint64_t began, cpu; };

/// Whether a file under `home` is open in the process. Apple runs each machine in a process of its own, with the machine's disk open.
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

/// What the whole Mac uses: the ticks its CPUs were busy and all their ticks, both since the first call, and the bytes of memory in use.
static void mac_usage(uint64_t *busy, uint64_t *ticks, uint64_t *memory) {
    static mach_port_t host;
    static host_cpu_load_info_data_t last;
    static uint64_t all_busy, all;
    if (!host) host = mach_host_self();
    host_cpu_load_info_data_t cpu;
    mach_msg_type_number_t size = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&cpu, &size) == KERN_SUCCESS) {
        for (int i = 0; i < CPU_STATE_MAX; i++) {
            // The kernel counts in 32 bits and starts again from 0. The difference is right even then.
            uint32_t more = cpu.cpu_ticks[i] - last.cpu_ticks[i];
            all += more;
            if (i != CPU_STATE_IDLE) all_busy += more;
        }
        last = cpu;
    }
    *busy = all_busy;
    *ticks = all;
    // The same sum as "Memory Used" in Activity Monitor. Files that macOS only keeps in case they are read again do not count.
    vm_statistics64_data_t vm;
    size = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &size) != KERN_SUCCESS) return;
    *memory = ((uint64_t)vm.internal_page_count - vm.purgeable_count + vm.wire_count + vm.compressor_page_count) * vm_kernel_page_size;
}

/// For use inside a macOS machine: prints the microseconds of CPU that all of it has used, and the kilobytes of memory in use.
void stoker_load(void) {
    uint64_t busy = 0, ticks = 0, memory = 0;
    mac_usage(&busy, &ticks, &memory);
    printf("%llu\n%llu\n", busy * (1000000 / CLK_TCK), memory / 1024);
}

/// Adds up Stoker's processes: the nanoseconds of CPU they have used since the first call, and the bytes of memory they have now.
/// After those come the CPUs and the memory that the Mac has, and what `mac_usage` says.
void stoker_usage(const char *home_bytes, size_t home_length, uint64_t *sums, size_t count) {
    static struct seen last[MOST];
    static int known;
    static uint64_t used;
    if (count < 7) return;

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
    mac_usage(&sums[4], &sums[5], &sums[6]);
}
