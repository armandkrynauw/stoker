#import <Foundation/Foundation.h>
#import <Virtualization/Virtualization.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <unistd.h>

struct ends { int from, to; bool tell; };

static void *pump(void *given) {
    struct ends e = *(struct ends *)given;
    free(given);
    char some[65536];
    ssize_t n;
    while ((n = read(e.from, some, sizeof some)) > 0)
        for (ssize_t at = 0; at < n;) {
            ssize_t sent = write(e.to, some + at, n - at);
            if (sent <= 0) goto done;
            at += sent;
        }
done:
    if (e.tell) shutdown(e.to, SHUT_WR);
    return NULL;
}

static bool begin(pthread_t *thread, void *(*work)(void *), int from, int to, bool tell) {
    struct ends *e = malloc(sizeof *e);
    *e = (struct ends){from, to, tell};
    pthread_attr_t small;
    pthread_attr_init(&small);
    pthread_attr_setstacksize(&small, 256 << 10);
    bool ok = pthread_create(thread, &small, work, e) == 0;
    pthread_attr_destroy(&small);
    if (!ok) free(e);
    return ok;
}

/// Carries both ways until `to` is done. With `tell`, that one also hears when `from` has said everything.
static void *carry(void *given) {
    struct ends e = *(struct ends *)given;
    free(given);
    pthread_t back;
    if (begin(&back, pump, e.from, e.to, e.tell)) {
        struct ends *answer = malloc(sizeof *answer);
        *answer = (struct ends){e.to, e.from, true};
        pump(answer);
        shutdown(e.from, SHUT_RDWR);
        shutdown(e.to, SHUT_RDWR);
        pthread_join(back, NULL);
    }
    close(e.from);
    close(e.to);
    return NULL;
}

/// Threads of its own, because those that macOS lends are few, and one connection that waits would keep two of them.
static void join(int near, int far, bool tell) {
    pthread_t one;
    if (begin(&one, carry, near, far, tell)) pthread_detach(one); else { close(near); close(far); }
}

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

/// Carries what a macOS machine sends to the network to Stoker's door, which listens on this port of the Mac.
@interface Way : NSObject <VZVirtioSocketListenerDelegate>
@property unsigned int port;
@end
@implementation Way
- (BOOL)listener:(VZVirtioSocketListener *)listener shouldAcceptNewConnection:(VZVirtioSocketConnection *)found fromSocketDevice:(VZVirtioSocketDevice *)line {
    int far = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in at = {.sin_len = sizeof at, .sin_family = AF_INET, .sin_port = htons(self.port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    if (connect(far, (struct sockaddr *)&at, sizeof at) != 0) { close(far); return NO; }
    join(dup(found.fileDescriptor), far, true);
    return YES;
}
@end

/// A network cable that leads to this process and no further. macOS calls itself offline without a network, and then does
/// not even use its proxy. It also asks who its router is, and waits for seconds without an answer.
static VZNetworkDeviceAttachment *nowhere(void) {
    int ends[2];
    if (socketpair(AF_UNIX, SOCK_DGRAM, 0, ends) != 0) return nil;
    int near = ends[1];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        const unsigned char router[] = {0x52, 0x5e, 0x70, 0, 0, 1};
        unsigned char f[65536];
        ssize_t n;
        while ((n = read(near, f, sizeof f)) > 0) {
            // Ethernet, then ARP: who has the router's address? Turned around, the same frame is the answer.
            if (n < 42 || f[12] != 8 || f[13] != 6 || f[21] != 1 || memcmp(f + 38, (unsigned char[]){192, 168, 200, 1}, 4) != 0) continue;
            unsigned char asked[4];
            memcpy(asked, f + 38, 4);
            memcpy(f, f + 22, 6);
            memcpy(f + 32, f + 22, 10);
            memcpy(f + 6, router, 6);
            memcpy(f + 22, router, 6);
            memcpy(f + 28, asked, 4);
            f[21] = 2;
            write(near, f, 42);
        }
    });
    return [[VZFileHandleNetworkDeviceAttachment alloc] initWithFileHandle:[[NSFileHandle alloc] initWithFileDescriptor:ends[0] closeOnDealloc:NO]];
}

/// What a macOS machine has besides what every machine has. `model` is the kind of Mac that its disk was installed for.
static bool dress_mac(VZVirtualMachineConfiguration *c, NSURL *here, NSError **error) {
    VZMacPlatformConfiguration *mac = [[VZMacPlatformConfiguration alloc] init];
    NSData *model = [NSData dataWithContentsOfURL:[here URLByAppendingPathComponent:@"model"] options:0 error:error];
    if (!model) return false;
    mac.hardwareModel = [[VZMacHardwareModel alloc] initWithDataRepresentation:model];
    if (!mac.hardwareModel.supported) { fprintf(stderr, "This Mac cannot run the copy of macOS in the image.\n"); exit(1); }
    // Each copy is another Mac.
    mac.machineIdentifier = [VZMacMachineIdentifier new];
    mac.auxiliaryStorage = [[VZMacAuxiliaryStorage alloc] initWithURL:[here URLByAppendingPathComponent:@"nvram"]];
    c.platform = mac;
    c.bootLoader = [[VZMacOSBootLoader alloc] init];
    // Nobody sees the screen, but nobody can log in without one.
    VZMacGraphicsDeviceConfiguration *screen = [[VZMacGraphicsDeviceConfiguration alloc] init];
    screen.displays = @[[[VZMacGraphicsDisplayConfiguration alloc] initWithWidthInPixels:1280 heightInPixels:800 pixelsPerInch:80]];
    c.graphicsDevices = @[screen];
    c.keyboards = @[[[VZUSBKeyboardConfiguration alloc] init]];
    c.pointingDevices = @[[[VZUSBScreenCoordinatePointingDeviceConfiguration alloc] init]];
    return true;
}

static bool dress_linux(VZVirtualMachineConfiguration *c, NSURL *here, NSString *boot, NSError **error) {
    VZLinuxBootLoader *loader = [[VZLinuxBootLoader alloc] initWithKernelURL:[here URLByAppendingPathComponent:@"kernel"]];
    loader.commandLine = boot;
    c.bootLoader = loader;
    if (VZLinuxRosettaDirectoryShare.availability == VZLinuxRosettaAvailabilityInstalled) {
        VZVirtioFileSystemDeviceConfiguration *rosetta = [[VZVirtioFileSystemDeviceConfiguration alloc] initWithTag:@"rosetta"];
        rosetta.share = [[VZLinuxRosettaDirectoryShare alloc] initWithError:error];
        if (rosetta.share) c.directorySharingDevices = @[rosetta];
    }
    VZVirtioConsoleDeviceSerialPortConfiguration *console = [[VZVirtioConsoleDeviceSerialPortConfiguration alloc] init];
    console.attachment = [[VZFileSerialPortAttachment alloc] initWithURL:[here URLByAppendingPathComponent:@"console.log"] append:NO error:error];
    if (!console.attachment) return false;
    c.serialPorts = @[console];
    return true;
}

/// Runs the machine in `folder` until it shuts down. `keep` makes its disk survive a crash of the Mac. With a `door`, the
/// machine is a macOS one, whose only network is that port of the Mac.
int stoker_machine(const char *folder, size_t folder_length, const char *boot, size_t boot_length, const char *mac, size_t mac_length,
                   unsigned int cpus, unsigned int memory_gb, int keep, unsigned int door_port) {
    signal(SIGPIPE, SIG_IGN);
    if (chdir(text(folder, folder_length).fileSystemRepresentation) != 0) { perror("chdir"); return 1; }
    if (!hold()) { fprintf(stderr, "This machine already runs.\n"); return 1; }
    NSURL *here = [NSURL fileURLWithPath:NSFileManager.defaultManager.currentDirectoryPath isDirectory:YES];
    NSError *error = nil;

    VZVirtualMachineConfiguration *c = [VZVirtualMachineConfiguration new];
    if (!(door_port ? dress_mac(c, here, &error) : dress_linux(c, here, text(boot, boot_length), &error))) return refuse(error);
    c.CPUCount = cpus;
    c.memorySize = (unsigned long long)memory_gb << 30;

    VZDiskImageStorageDeviceAttachment *disk = [[VZDiskImageStorageDeviceAttachment alloc]
        initWithURL:[here URLByAppendingPathComponent:@"disk"] readOnly:NO cachingMode:VZDiskImageCachingModeCached
        synchronizationMode:keep ? VZDiskImageSynchronizationModeFsync : VZDiskImageSynchronizationModeNone error:&error];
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

    VZVirtioNetworkDeviceConfiguration *net = [[VZVirtioNetworkDeviceConfiguration alloc] init];
    net.attachment = door_port ? nowhere() : [[VZNATNetworkDeviceAttachment alloc] init];
    net.MACAddress = [[VZMACAddress alloc] initWithString:text(mac, mac_length)];
    c.networkDevices = @[net];
    c.entropyDevices = @[[[VZVirtioEntropyDeviceConfiguration alloc] init]];
    c.socketDevices = @[[[VZVirtioSocketDeviceConfiguration alloc] init]];
    if (![c validateWithError:&error]) return refuse(error);

    int door = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un at = {.sun_family = AF_UNIX, .sun_path = "door"};
    unlink("door");
    umask(0077);
    if (bind(door, (struct sockaddr *)&at, sizeof at) != 0 || listen(door, 16) != 0) { perror("door"); return 1; }

    dispatch_queue_t queue = dispatch_queue_create("machine", DISPATCH_QUEUE_SERIAL);
    VZVirtualMachine *machine = [[VZVirtualMachine alloc] initWithConfiguration:c queue:queue];
    Watch *watch = [Watch new];
    Way *way = [Way new];
    way.port = door_port;
    VZVirtioSocketListener *out = [VZVirtioSocketListener new];
    out.delegate = way;
    dispatch_sync(queue, ^{
        machine.delegate = watch;
        if (door_port) [(VZVirtioSocketDevice *)machine.socketDevices.firstObject setSocketListener:out forPort:1025];
        [machine startWithCompletionHandler:^(NSError *failed) { if (failed) exit(refuse(failed)); }];
    });

    for (;;) {
        int near = accept(door, NULL, NULL);
        if (near < 0) continue;
        dispatch_async(queue, ^{
            VZVirtioSocketDevice *line = (VZVirtioSocketDevice *)machine.socketDevices.firstObject;
            [line connectToPort:1024 completionHandler:^(VZVirtioSocketConnection *found, NSError *missing) {
                if (missing) { close(near); return; }
                join(near, dup(found.fileDescriptor), false);
            }];
        });
    }
}
