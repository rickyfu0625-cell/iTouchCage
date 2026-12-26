#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>

// Exercise the actual enumeration and selection path without connecting to hardware.
static NSArray<NSDictionary *> *inventory;
static CFArrayRef fakeDevices(void) {
    NSMutableArray *list = [NSMutableArray array];
    for (NSUInteger i = 1; i <= inventory.count; i++)
        [list addObject:@(i)];
    return CFBridgingRetain(list);
}
static io_service_t fakeService(void *device) { return [(__bridge NSNumber *)device unsignedIntValue]; }
static bool fakeInternal(void *device) { return [inventory[fakeService(device) - 1][@"internal"] boolValue]; }
static bool fakeConforms(io_service_t s, const char *name) {
    return !strcmp(name, "AppleMultitouchDevice") && ![inventory[s - 1][@"otherClass"] boolValue];
}
static CFTypeRef fakeProperty(io_service_t s, CFStringRef key, CFAllocatorRef unused, IOOptionBits flags) {
    assert(!CFEqual(key, CFSTR("Product")));
    return CFBridgingRetain(inventory[s - 1][(__bridge NSString *)key]);
}
static kern_return_t fakeEntryID(io_service_t s, uint64_t *entry) {
    *entry = [inventory[s - 1][@"entry"] unsignedLongLongValue];
    return [inventory[s - 1][@"gone"] boolValue] ? KERN_FAILURE : KERN_SUCCESS;
}
static io_service_t disconnectedService(mach_port_t port, CFDictionaryRef matching) {
    CFRelease(matching);
    return IO_OBJECT_NULL;
}
#define IOServiceGetMatchingService disconnectedService
#define IOObjectConformsTo fakeConforms
#define IORegistryEntryCreateCFProperty fakeProperty
#define IORegistryEntryGetRegistryEntryID fakeEntryID
#define main appMain
#include "Guard.m"
#undef main
#undef IORegistryEntryGetRegistryEntryID
#undef IORegistryEntryCreateCFProperty
#undef IOObjectConformsTo
#undef IOServiceGetMatchingService

static NSDictionary *fixture(NSDictionary *changes) {
    NSMutableDictionary *device = [@{
        @"Transport" : @"Bluetooth",
        @"VendorID" : @76,
        @"HIDPointerAccelerationType" : @"HIDTrackpadAcceleration",
        @"entry" : @201
    } mutableCopy];
    [device addEntriesFromDictionary:changes];
    return device;
}
// Check discovery through the real refresh, disconnect and rescan paths.
@interface ScanApp : App
- (void)scanAfterTimeout;
- (void)checkEmptyScan;
- (void)simulateState:(NSNotificationName)name;
@end
@implementation ScanApp
- (void)reconcile {
    assert(!filtering && !tap);
}
- (void)scanAfterTimeout {
    loaded = YES;
    scanAt = 0;
    [self refresh:nil];
}
- (void)checkEmptyScan {
    assert(!pads[0].device && !pads[1].device && inventory.count == 0);
    lastDrawnFrame = 123;
    double retry = retryAt = now() + 2;
    [self scanAfterTimeout];
    assert(scanAt > now() && lastDrawnFrame == 123 && retryAt == retry);
}
- (void)simulateState:(NSNotificationName)name {
    [self workspaceStateChanged:[NSNotification notificationWithName:name object:nil]];
    assert((asleep || sessionInactive) == !healthTimer);
    assert(!previewTimer);
}
@end
static int starts, stops, callbacks, removals;
static int owners(void *d) { return (pads[ExternalPad].device == d) + (pads[BuiltInPad].device == d); }
static void fakeRegister(void *d, Frame callback) {
    assert(owners(d) == 1 && callback == frame);
    callbacks++;
}
static void fakeUnregister(void *d, Frame callback) {
    assert(!owners(d) && callback == frame);
    removals++;
}
static void fakeStart(void *d, int mode) {
    assert(owners(d) == 1 && mode == 0 && callbacks == starts + 1);
    starts++;
}
static void fakeStop(void *d, int mode) {
    assert(!owners(d) && mode == 0 && removals == stops + 1);
    stops++;
}
static ScanApp *scanner;
static void expectPads(uint64_t external, uint64_t builtIn) {
    assert(pads[ExternalPad].target == external && pads[BuiltInPad].target == builtIn);
    assert(starts - stops == !!external + !!builtIn);
    for (int k = 0; k < PadCount; k++) {
        PadState *p = &pads[k];
        assert(!!p->target == !!p->device && !!p->device == !!p->devices);
        if (p->device) {
            assert([inventory[fakeService(p->device) - 1][@"entry"] unsignedLongLongValue] == p->target);
            assert(fakeInternal(p->device) == (k == BuiltInPad));
        }
    }
}
static void check(NSArray *list, uint64_t expected) {
    inventory = list;
    [scanner scanAfterTimeout];
    expectPads(expected, 0);
}
int main(void) {
    @autoreleasepool {
        listDevices = fakeDevices;
        internal = fakeInternal;
        service = fakeService;
        regFrame = fakeRegister;
        unregFrame = fakeUnregister;
        startDevice = fakeStart;
        stopDevice = fakeStop;
        scanner = [ScanApp new];
        NSDictionary *builtIn = fixture(@{
            @"internal" : @YES,
            @"Transport" : @"FIFO",
            @"VendorID" : @0,
            @"entry" : @101,
            @"ActuationSupported" : @NO,
            @"Multitouch ID" : @1122
        });
        NSDictionary *mouse = fixture(@{
            @"HIDPointerAccelerationType" : @"HIDMouseAcceleration",
            @"Product" : @"Magic Trackpad",
            @"entry" : @102
        });
        NSDictionary *renamed = fixture(@{@"Product" : @"书桌", @"Multitouch ID" : @3344});
        NSDictionary *usb = fixture(
            @{@"Transport" : @"USB",
              @"VendorID" : @0x05ac,
              @"Product" : @"Magic Trackpad",
              @"entry" : @202});
        inventory = @[ builtIn, mouse ];
        [scanner scanAfterTimeout];
        expectPads(0, 101);
        assert(!pads[BuiltInPad].canPulse && !pads[BuiltInPad].actuatorID);
        inventory = @[ builtIn, mouse, renamed, usb ];
        discoverPads();
        expectPads(201, 101);
        assert(pads[ExternalPad].canPulse && starts == 2 && stops == 0);
        assert(pads[ExternalPad].actuatorID == 3344);
        discoverPads();
        assert(starts == 2 && stops == 0);
        detachPad(&pads[ExternalPad]);
        assert(!pads[ExternalPad].actuatorID && !pads[ExternalPad].canPulse);
        expectPads(0, 101);
        discoverPads();
        expectPads(201, 101);
        detachPad(&pads[BuiltInPad]);
        expectPads(201, 0);
        discoverPads();
        expectPads(201, 101);
        assert(starts == 4 && stops == 2);
        [scanner connect:scanner];
        expectPads(201, 101);
        assert(starts == 6 && stops == 4);
        [scanner simulateState:NSWorkspaceWillSleepNotification];
        expectPads(0, 0);
        [scanner simulateState:NSWorkspaceSessionDidResignActiveNotification];
        [scanner simulateState:NSWorkspaceDidWakeNotification];
        [scanner scanAfterTimeout];
        [scanner connect:scanner];
        expectPads(0, 0);
        [scanner simulateState:NSWorkspaceSessionDidBecomeActiveNotification];
        expectPads(201, 101);
        [scanner simulateState:NSWorkspaceDidWakeNotification];
        assert(starts == 8 && stops == 6);
        [scanner simulateState:NSWorkspaceWillSleepNotification];
        expectPads(0, 0);
        [scanner simulateState:NSWorkspaceDidWakeNotification];
        expectPads(201, 101);
        [scanner stopTimers];
        check(@[], 0);
        [scanner checkEmptyScan];
        check(@[ usb, renamed ], 202);
        check(@[ fixture(
                  @{@"internal" : @YES,
                    @"HIDPointerAccelerationType" : @"HIDMouseAcceleration"}) ],
              0);
        inventory = @[ builtIn, fixture(@{@"entry" : @101}), usb ];
        [scanner scanAfterTimeout];
        expectPads(202, 101);
        check(@[ fixture(@{@"Transport" : @"BluetoothLowEnergy", @"entry" : @303}) ], 303);
        check(@[ fixture(@{@"Product" : @"Desk Trackpad", @"entry" : @404}) ], 404);
        check(@[ fixture(@{@"VendorID" : @0x9999, @"Product" : @"Magic Trackpad"}) ], 0);
        check(@[ fixture(@{@"Transport" : @"Virtual"}), fixture(@{@"Transport" : @"FIFO"}) ], 0);
        check(@[ fixture(@{@"Transport" : @"USB"}), fixture(@{@"otherClass" : @YES}) ], 0);
        check(@[ fixture(@{@"gone" : @YES}), fixture(@{@"entry" : @0}), @{} ], 0);
        check(@[ fixture(@{@"gone" : @YES}), renamed ], 201);

        NSMutableDictionary *usageOnly = [fixture(@{}) mutableCopy];
        [usageOnly removeObjectForKey:@"HIDPointerAccelerationType"];
        check(@[ usageOnly ], 0);
        usageOnly[@"DeviceUsagePairs"] = @"invalid";
        check(@[ usageOnly ], 0);
        usageOnly[@"DeviceUsagePairs"] = @[
            @1,
            @{@"DeviceUsagePage" : @1,
              @"DeviceUsage" : @5},
            @{@"DeviceUsagePage" : @13,
              @"DeviceUsage" : @4}
        ];
        check(@[ usageOnly ], 0);
        usageOnly[@"DeviceUsagePairs"] = @[ @{@"DeviceUsagePage" : @13, @"DeviceUsage" : @5} ];
        check(@[ usageOnly ], 201);
        usageOnly[@"HIDPointerAccelerationType"] = @"HIDMouseAcceleration";
        check(@[ usageOnly ], 0);
        [scanner disconnect];
        expectPads(0, 0);
        assert(starts == stops && callbacks == removals);
        puts("PASS concurrent built-in and USB/Bluetooth pads, rename, rescan, independent reconnect, "
             "duplicates and non-trackpad exclusions");
    }
    return 0;
}
