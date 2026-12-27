#import <Foundation/Foundation.h>
#import <Virtualization/Virtualization.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <sys/resource.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <resolv.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>

static bool send_all(int to, const void *bytes, size_t length) {
    for (size_t at = 0; at < length;) {
        ssize_t sent = write(to, (const char *)bytes + at, length - at);
        if (sent <= 0) return false;
        at += sent;
    }
    return true;
}

static void pump(int from, int to) {
    char buffer[65536];
    ssize_t n;
    while ((n = read(from, buffer, sizeof buffer)) > 0 && send_all(to, buffer, n)) {}
    shutdown(from, SHUT_RD);
    shutdown(to, SHUT_WR);
}

static void *run_block(void *work) {
    @autoreleasepool { ((void (^)(void))CFBridgingRelease(work))(); }
    return NULL;
}

/// Runs `work` on a thread of its own, because a shared queue has too few for connections that last.
static bool apart(pthread_t *thread, void (^work)(void)) {
    pthread_attr_t loose;
    pthread_attr_init(&loose);
    if (!thread) pthread_attr_setdetachstate(&loose, PTHREAD_CREATE_DETACHED);
    pthread_t ignored;
    void *kept = (void *)CFBridgingRetain(work);
    bool ran = pthread_create(thread ?: &ignored, &loose, run_block, kept) == 0;
    if (!ran) CFRelease(kept);
    pthread_attr_destroy(&loose);
    return ran;
}

static void join(int near, int far) {
    pthread_t back;
    if (apart(&back, ^{ pump(far, near); })) {
        pump(near, far);
        pthread_join(back, NULL);
    }
    close(near);
    close(far);
}

/// Whether a job may reach `to`: the internet, but neither this Mac nor anything on a network it is part of.
static bool outside(struct in_addr to) {
    static const struct { const char *net; int bits; } closed[] = {
        {"0.0.0.0", 8}, {"10.0.0.0", 8}, {"100.64.0.0", 10}, {"127.0.0.0", 8}, {"169.254.0.0", 16}, {"172.16.0.0", 12},
        {"192.0.0.0", 24}, {"192.0.2.0", 24}, {"192.168.0.0", 16}, {"224.0.0.0", 3}};
    for (size_t i = 0; i < sizeof closed / sizeof *closed; i++)
        if (((ntohl(to.s_addr) ^ ntohl(inet_addr(closed[i].net))) >> (32 - closed[i].bits)) == 0) return false;
    struct ifaddrs *all;
    if (getifaddrs(&all) != 0) return false;
    bool clear = true;
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET) continue;
        in_addr_t own = ((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr, mask = INADDR_NONE;
        if (i->ifa_netmask && !(i->ifa_flags & IFF_POINTOPOINT)) mask = ((struct sockaddr_in *)i->ifa_netmask)->sin_addr.s_addr;
        if (((own ^ to.s_addr) & mask) == 0) clear = false;
    }
    freeifaddrs(all);
    return clear;
}

static bool take(int from, void *bytes, size_t length) { return recv(from, bytes, length, MSG_WAITALL) == (ssize_t)length; }

/// Answers questions about names, each after its length, as DNS does over TCP. This Mac's own DNS servers are asked.
static void answer_names(int near) {
    struct __res_state servers = {0};
    uint16_t length;
    unsigned char question[65536], answer[65536];
    if (res_ninit(&servers) == 0) {
        while (take(near, &length, 2) && take(near, question, ntohs(length))) {
            int n = res_nsend(&servers, question, ntohs(length), answer, sizeof answer);
            if (n <= 0) break;
            length = htons(n);
            if (!send_all(near, &length, 2) || !send_all(near, answer, n)) break;
        }
        res_ndestroy(&servers);
    }
}

/// Connects the machine to the address and port that it sends first. One byte back says that it worked.
static void serve(int near) {
    struct { struct in_addr to; in_port_t port; } __attribute__((packed)) want;
    if (!take(near, &want, sizeof want)) { close(near); return; }
    if (want.to.s_addr == inet_addr("192.0.2.1") && want.port == htons(53)) {
        if (send_all(near, "", 1)) answer_names(near);
        close(near);
        return;
    }
    struct sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET, .sin_port = want.port, .sin_addr = want.to};
    int far = outside(want.to) ? socket(AF_INET, SOCK_STREAM, 0) : -1, on = 1;
    if (far < 0 || connect(far, (struct sockaddr *)&to, sizeof to) != 0 || !send_all(near, "", 1)) {
        if (far >= 0) close(far);
        close(near);
        return;
    }
    setsockopt(far, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on);
    setsockopt(far, SOL_SOCKET, SO_KEEPALIVE, &on, sizeof on);
    join(near, far);
}

@interface Network : NSObject <VZVirtioSocketListenerDelegate>
@end
@implementation Network
- (BOOL)listener:(VZVirtioSocketListener *)listener shouldAcceptNewConnection:(VZVirtioSocketConnection *)connection
    fromSocketDevice:(VZVirtioSocketDevice *)device {
    int near = dup(connection.fileDescriptor);
    if (near < 0) return NO;
    if (apart(NULL, ^{ serve(near); })) return YES;
    close(near);
    return NO;
}
@end

@interface Watch : NSObject <VZVirtualMachineDelegate>
@end
@implementation Watch
- (void)guestDidStopVirtualMachine:(VZVirtualMachine *)machine { exit(0); }
- (void)virtualMachine:(VZVirtualMachine *)machine didStopWithError:(NSError *)error {
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
    exit(1);
}
@end

static int refuse(NSError *error) {
    fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
    return 1;
}

static NSString *text(const char *bytes, size_t length) {
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

/// Holds a lock on `held` for as long as the machine runs, with this process's id inside.
static bool hold(void) {
    int held = open("held", O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (held < 0) return false;
    // Somebody may be looking at this very moment whether the machine runs.
    for (int tries = 0; flock(held, LOCK_EX | LOCK_NB) != 0; tries++) {
        if (tries == 20) return false;
        usleep(50000);
    }
    ftruncate(held, 0);
    dprintf(held, "%d", getpid());
    return true;
}

/// Runs the machine in `folder` until it shuts down. The `first` start prepares a disk for others: it survives a crash of the Mac,
/// and has a network card. A job's machine has none, so it reaches only what `serve` allows.
int stoker_machine(const char *folder, size_t folder_length, const char *boot, size_t boot_length, const char *mac, size_t mac_length,
                   unsigned int cpus, unsigned int memory_gb, int first) {
    signal(SIGPIPE, SIG_IGN);
    if (chdir(text(folder, folder_length).fileSystemRepresentation) != 0) { perror("chdir"); return 1; }
    if (!hold()) { fprintf(stderr, "This machine already runs.\n"); return 1; }
    NSURL *here = [NSURL fileURLWithPath:NSFileManager.defaultManager.currentDirectoryPath isDirectory:YES];
    NSError *error = nil;

    VZLinuxBootLoader *loader = [[VZLinuxBootLoader alloc] initWithKernelURL:[here URLByAppendingPathComponent:@"kernel"]];
    loader.commandLine = text(boot, boot_length);

    VZVirtualMachineConfiguration *c = [VZVirtualMachineConfiguration new];
    c.bootLoader = loader;
    c.CPUCount = cpus;
    c.memorySize = (unsigned long long)memory_gb << 30;

    VZDiskImageStorageDeviceAttachment *disk = [[VZDiskImageStorageDeviceAttachment alloc]
        initWithURL:[here URLByAppendingPathComponent:@"disk"] readOnly:NO cachingMode:VZDiskImageCachingModeCached
        synchronizationMode:first ? VZDiskImageSynchronizationModeFsync : VZDiskImageSynchronizationModeNone error:&error];
    if (!disk) return refuse(error);
    NSMutableArray *disks = [NSMutableArray arrayWithObject:[[VZVirtioBlockDeviceConfiguration alloc] initWithAttachment:disk]];
    NSURL *seed = [here URLByAppendingPathComponent:@"seed.iso"];
    if ([NSFileManager.defaultManager fileExistsAtPath:seed.path]) {
        VZDiskImageStorageDeviceAttachment *first = [[VZDiskImageStorageDeviceAttachment alloc] initWithURL:seed readOnly:YES error:&error];
        if (!first) return refuse(error);
        [disks addObject:[[VZVirtioBlockDeviceConfiguration alloc] initWithAttachment:first]];
    }
    NSURL *cache = [here URLByAppendingPathComponent:@"cache"];
    if ([NSFileManager.defaultManager fileExistsAtPath:cache.path]) {
        VZDiskImageStorageDeviceAttachment *second = [[VZDiskImageStorageDeviceAttachment alloc]
            initWithURL:cache readOnly:NO cachingMode:VZDiskImageCachingModeCached synchronizationMode:VZDiskImageSynchronizationModeNone error:&error];
        if (!second) return refuse(error);
        [disks addObject:[[VZVirtioBlockDeviceConfiguration alloc] initWithAttachment:second]];
    }
    c.storageDevices = disks;

    if (first) {
        VZVirtioNetworkDeviceConfiguration *net = [[VZVirtioNetworkDeviceConfiguration alloc] init];
        net.attachment = [[VZNATNetworkDeviceAttachment alloc] init];
        net.MACAddress = [[VZMACAddress alloc] initWithString:text(mac, mac_length)];
        c.networkDevices = @[net];
    }
    c.entropyDevices = @[[[VZVirtioEntropyDeviceConfiguration alloc] init]];
    c.socketDevices = @[[[VZVirtioSocketDeviceConfiguration alloc] init]];
    if (VZLinuxRosettaDirectoryShare.availability == VZLinuxRosettaAvailabilityInstalled) {
        VZVirtioFileSystemDeviceConfiguration *rosetta = [[VZVirtioFileSystemDeviceConfiguration alloc] initWithTag:@"rosetta"];
        rosetta.share = [[VZLinuxRosettaDirectoryShare alloc] initWithError:&error];
        if (rosetta.share) c.directorySharingDevices = @[rosetta];
    }

    VZVirtioConsoleDeviceSerialPortConfiguration *console = [[VZVirtioConsoleDeviceSerialPortConfiguration alloc] init];
    console.attachment = [[VZFileSerialPortAttachment alloc] initWithURL:[here URLByAppendingPathComponent:@"console.log"] append:NO error:&error];
    if (!console.attachment) return refuse(error);
    c.serialPorts = @[console];
    if (![c validateWithError:&error]) return refuse(error);

    int door = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un at = {.sun_family = AF_UNIX, .sun_path = "door"};
    unlink("door");
    umask(0077);
    if (bind(door, (struct sockaddr *)&at, sizeof at) != 0 || listen(door, 16) != 0) { perror("door"); return 1; }

    dispatch_queue_t queue = dispatch_queue_create("machine", DISPATCH_QUEUE_SERIAL);
    VZVirtualMachine *machine = [[VZVirtualMachine alloc] initWithConfiguration:c queue:queue];
    Watch *watch = [Watch new];
    static Network *network; // The listener does not hold on to it.
    network = [Network new];
    VZVirtioSocketListener *way_out = [VZVirtioSocketListener new];
    way_out.delegate = network;
    struct rlimit files = {OPEN_MAX, OPEN_MAX};
    setrlimit(RLIMIT_NOFILE, &files);
    dispatch_sync(queue, ^{
        machine.delegate = watch;
        [(VZVirtioSocketDevice *)machine.socketDevices.firstObject setSocketListener:way_out forPort:1025];
        [machine startWithCompletionHandler:^(NSError *failed) { if (failed) exit(refuse(failed)); }];
    });

    for (;;) {
        int near = accept(door, NULL, NULL);
        if (near < 0) continue;
        dispatch_async(queue, ^{
            VZVirtioSocketDevice *line = (VZVirtioSocketDevice *)machine.socketDevices.firstObject;
            [line connectToPort:1024 completionHandler:^(VZVirtioSocketConnection *found, NSError *missing) {
                if (missing) { close(near); return; }
                int far = dup(found.fileDescriptor);
                if (far < 0 || !apart(NULL, ^{ join(near, far); })) { close(near); close(far); }
            }];
        });
    }
}
