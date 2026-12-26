#import <Foundation/Foundation.h>
#import <Virtualization/Virtualization.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>

static void pump(int from, int to) {
    char buffer[65536];
    ssize_t n;
    while ((n = read(from, buffer, sizeof buffer)) > 0)
        for (ssize_t at = 0; at < n;) {
            ssize_t sent = write(to, buffer + at, n - at);
            if (sent <= 0) return;
            at += sent;
        }
}

static void join(int near, int far) {
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    dispatch_group_t both = dispatch_group_create();
    dispatch_group_async(both, q, ^{ pump(near, far); });
    dispatch_group_async(both, q, ^{ pump(far, near); shutdown(near, SHUT_RDWR); shutdown(far, SHUT_RDWR); });
    dispatch_group_notify(both, q, ^{ close(near); close(far); });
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

/// Runs the machine in `folder` until it shuts down. `keep` makes its disk survive a crash of the Mac.
int stoker_machine(const char *folder, size_t folder_length, const char *boot, size_t boot_length, const char *mac, size_t mac_length,
                   unsigned int cpus, unsigned int memory_gb, int keep) {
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
    net.attachment = [[VZNATNetworkDeviceAttachment alloc] init];
    net.MACAddress = [[VZMACAddress alloc] initWithString:text(mac, mac_length)];
    c.networkDevices = @[net];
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
    dispatch_sync(queue, ^{
        machine.delegate = watch;
        [machine startWithCompletionHandler:^(NSError *failed) { if (failed) exit(refuse(failed)); }];
    });

    for (;;) {
        int near = accept(door, NULL, NULL);
        if (near < 0) continue;
        dispatch_async(queue, ^{
            VZVirtioSocketDevice *line = (VZVirtioSocketDevice *)machine.socketDevices.firstObject;
            [line connectToPort:1024 completionHandler:^(VZVirtioSocketConnection *found, NSError *missing) {
                if (missing) { close(near); return; }
                join(near, dup(found.fileDescriptor));
            }];
        });
    }
}
