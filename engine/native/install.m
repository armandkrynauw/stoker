// Finds and installs a copy of macOS for the machines that need one.
#import <Foundation/Foundation.h>
#import <Virtualization/Virtualization.h>
#include <fcntl.h>
#include <unistd.h>

static NSString *text(const char *bytes, size_t length) {
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

static int refuse(NSError *error) {
    NSError *why = error.userInfo[NSUnderlyingErrorKey];
    fprintf(stderr, "%s%s%s\n", error.localizedDescription.UTF8String, why ? " " : "", why ? why.localizedDescription.UTF8String : "");
    return 1;
}

/// Writes the address of the newest macOS that this Mac can run in a machine, and answers how long it is, or 0.
unsigned int stoker_newest_macos(char *out, size_t most) {
    __block unsigned int length = 0;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [VZMacOSRestoreImage fetchLatestSupportedWithCompletionHandler:^(VZMacOSRestoreImage *found, NSError *error) {
        const char *at = found.URL.absoluteString.UTF8String;
        if (!found) refuse(error);
        else if (strlen(at) < most) { length = (unsigned int)strlen(at); memcpy(out, at, length); }
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
    return length;
}

/// Installs macOS from the file `from` into `disk`, `nvram` and `model` in `folder`, and prints how far it is.
int stoker_install_macos(const char *folder, size_t folder_length, const char *from, size_t from_length, unsigned int disk_gb) {
    if (chdir(text(folder, folder_length).fileSystemRepresentation) != 0) { perror("chdir"); return 1; }
    NSURL *here = [NSURL fileURLWithPath:NSFileManager.defaultManager.currentDirectoryPath isDirectory:YES];
    NSURL *source = [NSURL fileURLWithPath:text(from, from_length)];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block VZMacOSConfigurationRequirements *wants = nil;
    __block NSError *failed = nil;
    [VZMacOSRestoreImage loadFileURL:source completionHandler:^(VZMacOSRestoreImage *found, NSError *error) {
        wants = found.mostFeaturefulSupportedConfiguration;
        failed = error;
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (failed) return refuse(failed);
    if (!wants) { fprintf(stderr, "This Mac cannot run that version of macOS in a machine.\n"); return 1; }

    // Takes no space until something is written.
    int disk = open("disk", O_RDWR | O_CREAT | O_TRUNC, 0600);
    if (disk < 0 || ftruncate(disk, (off_t)disk_gb * 1000000000) != 0) { perror("disk"); return 1; }
    close(disk);
    NSError *error = nil;
    VZMacPlatformConfiguration *mac = [[VZMacPlatformConfiguration alloc] init];
    mac.hardwareModel = wants.hardwareModel;
    mac.machineIdentifier = [[VZMacMachineIdentifier alloc] init];
    mac.auxiliaryStorage = [[VZMacAuxiliaryStorage alloc] initCreatingStorageAtURL:[here URLByAppendingPathComponent:@"nvram"] hardwareModel:wants.hardwareModel
                                                                          options:VZMacAuxiliaryStorageInitializationOptionAllowOverwrite error:&error];
    if (!mac.auxiliaryStorage) return refuse(error);
    if (![wants.hardwareModel.dataRepresentation writeToURL:[here URLByAppendingPathComponent:@"model"] options:NSDataWritingAtomic error:&error]) return refuse(error);

    VZVirtualMachineConfiguration *c = [[VZVirtualMachineConfiguration alloc] init];
    c.platform = mac;
    c.bootLoader = [[VZMacOSBootLoader alloc] init];
    c.CPUCount = MAX(wants.minimumSupportedCPUCount, 4);
    c.memorySize = MAX(wants.minimumSupportedMemorySize, 8ull << 30);
    VZDiskImageStorageDeviceAttachment *drive = [[VZDiskImageStorageDeviceAttachment alloc] initWithURL:[here URLByAppendingPathComponent:@"disk"] readOnly:NO error:&error];
    if (!drive) return refuse(error);
    c.storageDevices = @[[[VZVirtioBlockDeviceConfiguration alloc] initWithAttachment:drive]];
    VZMacGraphicsDeviceConfiguration *screen = [[VZMacGraphicsDeviceConfiguration alloc] init];
    screen.displays = @[[[VZMacGraphicsDisplayConfiguration alloc] initWithWidthInPixels:1280 heightInPixels:800 pixelsPerInch:80]];
    c.graphicsDevices = @[screen];
    if (![c validateWithError:&error]) return refuse(error);

    dispatch_queue_t queue = dispatch_queue_create("install", DISPATCH_QUEUE_SERIAL);
    VZVirtualMachine *machine = [[VZVirtualMachine alloc] initWithConfiguration:c queue:queue];
    __block VZMacOSInstaller *installer = nil;
    dispatch_sync(queue, ^{
        installer = [[VZMacOSInstaller alloc] initWithVirtualMachine:machine restoreImageURL:source];
        [installer installWithCompletionHandler:^(NSError *why) { failed = why; dispatch_semaphore_signal(done); }];
    });
    int said = -1;
    while (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) != 0) {
        int percent = (int)(installer.progress.fractionCompleted * 100);
        if (percent != said) { printf("%d%%\n", percent); fflush(stdout); said = percent; }
    }
    return failed ? refuse(failed) : 0;
}
