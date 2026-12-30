// Opens what a job has locked, so that its folder can be deleted.
#include <fts.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <unistd.h>

// The kernel's own header has this as kauth_filesec. A count of -1 stands for no rules at all.
struct rules { uint32_t magic; uint8_t owner[16], group[16]; uint32_t count, flags; };
enum { MAGIC = 0x012cc16d };

/// Takes the access rules off one thing. `chmod -N` follows links, so a job could point it at files of the user, and it opens
/// what it changes, which waits forever for a pipe and fails for a socket. This does neither.
static void free_of_rules(const char *path) {
    struct attrlist what = { .bitmapcount = ATTR_BIT_MAP_COUNT, .commonattr = ATTR_CMN_EXTENDED_SECURITY };
    struct { attrreference_t at; struct rules rules; } none;
    memset(&none, 0, sizeof none);
    none.at.attr_dataoffset = offsetof(__typeof__(none), rules);
    none.at.attr_length = sizeof none.rules;
    none.rules.magic = MAGIC;
    none.rules.count = UINT32_MAX;
    setattrlist(path, &what, &none, sizeof none, FSOPT_NOFOLLOW);
}

/// Unlocks a folder and all in it. A folder is opened before fts reads it. fts changes the working directory of the process,
/// so this needs one of its own.
void stoker_unlock(const char *folder, size_t length) {
    char path[1024];
    if (length == 0 || length >= sizeof path) return;
    memcpy(path, folder, length);
    path[length] = 0;
    char *const from[] = { path, NULL };
    FTS *walk = fts_open(from, FTS_PHYSICAL, NULL);
    if (walk == NULL) return;
    for (FTSENT *e; (e = fts_read(walk)) != NULL;) {
        if (e->fts_info == FTS_DP) continue;
        lchflags(e->fts_accpath, 0);
        free_of_rules(e->fts_accpath);
        if (e->fts_info == FTS_D) lchmod(e->fts_accpath, 0700);
        // A folder can also hide what it is. Now that its rules are gone, it is worth another look.
        if (e->fts_info == FTS_NS && e->fts_number++ == 0) fts_set(walk, e, FTS_AGAIN);
    }
    fts_close(walk);
}
