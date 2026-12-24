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
// Keep the app's connect, disconnect and rescan paths, without opening an event tap.
@interface ScanApp : App
- (void)scanAfterTimeout;
@end
@implementation ScanApp
- (void)reconcile {
    assert(ready == !!pad && !filtering && !tap);
}
- (void)scanAfterTimeout {
    loaded = YES;
    checkAt = scanAt = 0;
    [self refresh:nil];
}
@end

static int starts, stops;
static void fakeCallback(void *d, Frame callback) { assert(d == pad && callback == frame); }
static void fakeStart(void *d, int mode) {
    assert(d == pad && mode == 0 && starts == stops);
    starts++;
}
static void fakeStop(void *d, int mode) {
    assert(d == pad && mode == 0 && starts == stops + 1);
    stops++;
}
static ScanApp *scanner;
static void check(NSArray *list, uint64_t expected) {
    inventory = list;
    [scanner scanAfterTimeout];
    assert(target == expected && !!pad == !!expected);
    assert(starts - stops == !!expected);
    if (pad)
        assert([inventory[fakeService(pad) - 1][@"entry"] unsignedLongLongValue] == expected);
}
int main(void) {
    @autoreleasepool {
        listDevices = fakeDevices;
        internal = fakeInternal;
        service = fakeService;
        regFrame = unregFrame = fakeCallback;
        startDevice = fakeStart;
        stopDevice = fakeStop;
        scanner = [ScanApp new];
        NSDictionary *builtIn = fixture(@{@"internal" : @YES, @"entry" : @101});
        NSDictionary *mouse = fixture(@{
            @"HIDPointerAccelerationType" : @"HIDMouseAcceleration",
            @"Product" : @"Magic Trackpad",
            @"entry" : @102
        });
        NSDictionary *renamed = fixture(@{@"Product" : @"书桌"});
        NSDictionary *usb = fixture(
            @{@"Transport" : @"USB",
              @"VendorID" : @0x05ac,
              @"Product" : @"Magic Trackpad",
              @"entry" : @202});
        check(@[ builtIn, mouse ], 0);
        check(@[ builtIn, mouse, renamed, usb ], 201);
        check(@[], 0);
        check(@[ usb, renamed ], 202);
        [scanner connect:nil];
        assert(target == 202 && starts == 3 && stops == 2);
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
        assert(starts == stops && !devices && !pad && !target);
        puts("PASS renamed, unnamed and reconnected external trackpads, USB/Bluetooth, mouse and internal "
             "exclusions");
    }
    return 0;
}
