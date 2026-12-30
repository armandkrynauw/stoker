// Finds the processes of one job on the Mac itself. The rules of its sandbox carry a random name that no other process has,
// and everything that the job starts has the same rules, also a process that hides from its parent.
#include <libproc.h>
#include <mach/mach_time.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// macOS has no header for it. It answers 0 for allowed and 1 for refused.
extern int sandbox_check(pid_t, const char *, int, ...);
enum { GLOBAL_NAME = 2, NO_REPORT = 0x40000000, MOST = 4096 };

/// Fills `found` with the processes whose sandbox allows the job's own name and refuses one that no sandbox knows.
/// A process without a sandbox allows both, and somebody else's refuses both.
static int marked(const char *mark, size_t length, pid_t *found) {
    static pid_t all[16384];
    char own[128], none[128];
    if (length != 32) return 0;
    snprintf(own, sizeof own, "local.stoker.job.%.32s", mark);
    snprintf(none, sizeof none, "local.stoker.not.%.32s", mark);
    int count = 0, pids = proc_listallpids(all, sizeof all);
    for (int i = 0; i < pids && count < MOST; i++) {
        if (all[i] <= 1 || all[i] == getpid()) continue;
        if (sandbox_check(all[i], "mach-lookup", GLOBAL_NAME | NO_REPORT, own) != 0) continue;
        if (sandbox_check(all[i], "mach-lookup", GLOBAL_NAME | NO_REPORT, none) != 1) continue;
        found[count++] = all[i];
    }
    return count;
}

/// Answers how many processes the job has. `sums` gets the microseconds of CPU they have used since the first call, and the
/// kilobytes of memory they have now.
int stoker_marked(const char *mark, size_t length, uint64_t *sums, size_t count) {
    static struct { pid_t pid; uint64_t began, cpu; } last[MOST], now[MOST];
    static int known;
    static uint64_t used;
    static pid_t found[MOST];
    if (count < 2) return 0;
    int all = marked(mark, length, found), kept = 0;
    uint64_t memory = 0;
    for (int i = 0; i < all; i++) {
        struct rusage_info_v4 use;
        if (proc_pid_rusage(found[i], RUSAGE_INFO_V4, (rusage_info_t *)&use) != 0) continue;
        uint64_t cpu = use.ri_user_time + use.ri_system_time, had = 0;
        for (int j = 0; j < known; j++) if (last[j].pid == found[i] && last[j].began == use.ri_proc_start_abstime) had = last[j].cpu;
        used += cpu - had;
        memory += use.ri_phys_footprint;
        now[kept].pid = found[i];
        now[kept].began = use.ri_proc_start_abstime;
        now[kept++].cpu = cpu;
    }
    memcpy(last, now, sizeof last);
    known = kept;
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    sums[0] = used * base.numer / base.denom / 1000;
    sums[1] = memory / 1024;
    return all;
}

/// Ends every process of the job, and answers how many are left. They are all halted first, so that none can start another.
int stoker_end(const char *mark, size_t length) {
    static pid_t found[MOST];
    int left = 0;
    for (int round = 0; round < 50; round++) {
        left = marked(mark, length, found);
        if (left == 0) return 0;
        for (int i = 0; i < left; i++) kill(found[i], SIGSTOP);
        left = marked(mark, length, found);
        for (int i = 0; i < left; i++) kill(found[i], SIGKILL);
        usleep(20000);
    }
    return left;
}
