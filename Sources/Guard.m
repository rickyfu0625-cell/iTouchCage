#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDUsageTables.h>
#import <IOKit/usb/AppleUSBDefinitions.h>
#import <dlfcn.h>
#import <os/lock.h>
#import <assert.h>

typedef struct {
    int frame;
    double timestamp;
    int ident, state, finger, hand;
    float x, y, vx, vy, size;
    int pressure;
    float angle, major, minor, absolute[4];
    int unknown[2];
    float density;
} Touch;
_Static_assert(sizeof(Touch) == 96, "Contact format");
typedef int (*Frame)(void *, Touch *, int, double, int);
static CFArrayRef (*listDevices)(void);
static io_service_t (*service)(void *);
static bool (*internal)(void *);
static void (*regFrame)(void *, Frame), (*unregFrame)(void *, Frame);
static void (*startDevice)(void *, int), (*stopDevice)(void *, int);
static CFTypeRef (*copyHID)(CGEventRef);
static uint64_t (*sender)(CFTypeRef);
static BOOL loadAPIs(void) {
    void *lib =
        dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!lib)
        return NO;
#define GET(f, n)                                                                                            \
    if (!(f = dlsym(lib, "MT" #n)))                                                                          \
    return NO
    GET(listDevices, DeviceCreateList);
    GET(service, DeviceGetService);
    GET(internal, DeviceIsBuiltIn);
    GET(regFrame, RegisterContactFrameCallback);
    GET(unregFrame, UnregisterContactFrameCallback);
    GET(startDevice, DeviceStart);
    GET(stopDevice, DeviceStop);
    copyHID = dlsym(RTLD_DEFAULT, "CGEventCopyIOHIDEvent");
    sender = dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID");
    return copyHID && sender;
}
static CFArrayRef devices;
static _Atomic(void *) pad;
static uint64_t target;

static id deviceProperty(io_service_t s, CFStringRef key) {
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(s, key, NULL, 0));
}

// Bluetooth can publish a user-assigned name as Product. Identify the external
// Apple hardware and its pointing-device role without reading a personal name.
static BOOL isAppleTrackpad(io_service_t s) {
    if (!s || !IOObjectConformsTo(s, "AppleMultitouchDevice"))
        return NO;
    id transport = deviceProperty(s, CFSTR(kIOHIDTransportKey));
    BOOL bluetooth = [transport isEqual:@kIOHIDTransportBluetoothValue] ||
                     [transport isEqual:@kIOHIDTransportBluetoothLowEnergyValue];
    if (!bluetooth && ![transport isEqual:@kIOHIDTransportUSBValue])
        return NO;
    // Bluetooth can report Apple's company identifier (0x004c) or its USB vendor ID.
    id vendor = deviceProperty(s, CFSTR(kIOHIDVendorIDKey));
    if (![vendor isEqual:@(kIOUSBAppleVendorID)] && !(bluetooth && [vendor isEqual:@(0x004c)]))
        return NO;
    id pointer = deviceProperty(s, CFSTR(kIOHIDPointerAccelerationTypeKey));
    if (pointer)
        return [pointer isEqual:@kIOHIDTrackpadAccelerationType];

    // Some services only advertise the HID digitizer / touch pad usage.
    id usages = deviceProperty(s, CFSTR(kIOHIDDeviceUsagePairsKey));
    if ([usages isKindOfClass:NSArray.class]) {
        for (id usage in usages) {
            if ([usage isKindOfClass:NSDictionary.class] &&
                [usage[@kIOHIDDeviceUsagePageKey] isEqual:@(kHIDPage_Digitizer)] &&
                [usage[@kIOHIDDeviceUsageKey] isEqual:@(kHIDUsage_Dig_TouchPad)])
                return YES;
        }
    }
    return NO;
}

static BOOL findPad(void) {
    devices = listDevices();
    if (!devices)
        return NO;
    for (int i = 0; i < CFArrayGetCount(devices); i++) {
        void *d = (void *)CFArrayGetValueAtIndex(devices, i);
        if (internal(d))
            continue;
        io_service_t s = service(d);
        uint64_t entry = 0;
        if (isAppleTrackpad(s) && IORegistryEntryGetRegistryEntryID(s, &entry) == KERN_SUCCESS && entry) {
            target = entry;
            pad = d;
            return YES;
        }
    }
    return NO;
}
#include "Cursor.h"
typedef struct {
    double left, right, bottom, top;
} Margins;
typedef struct {
    int count;
    CGPoint p[16];
    int edge;
    BOOL invalid;
    double until, clickUntil;
    uint64_t epoch;
    double movingUntil;
    int ident;
    BOOL edgeTriple;
    double frameTime;
    int ids[16];
    uint16_t edgeMask;
    double entered[16], travel[16];
    CGPoint origin[16];
    BOOL solo, tapCandidate;
    double centerTapThrough;
} Contacts;
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static Contacts current;
static Margins margin = {.20, .20, 0, 0};
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
// Sliders run left, right, top, bottom. Touch coordinates start at
// the lower left, so keep the translation in one place.
static Margins marginsFromControls(double left, double right, double top, double bottom) {
    return (Margins){.left = left, .right = right, .top = top, .bottom = bottom};
}
static BOOL inBand(CGPoint p, Margins m) {
    // The device supplies float coordinates. Compare in that precision, so
    // the exact inner boundary is usable on all four sides.
    return (float)p.x < (float)m.left || (float)p.x > (float)(1 - m.right) || (float)p.y < (float)m.bottom ||
           (float)p.y > (float)(1 - m.top);
}
#include "Bands.h"
// Classify this frame only. Preserve accepted button pairs in shouldDrop.
static int frame(void *device, Touch *t, int count, double stamp, int index) {
    if (device != pad)
        return 0;
    double time = now();
    os_unfair_lock_lock(&lock);
    Contacts next = {.frameTime = time};
    if (count > 16 || count < 0 || (count && !t))
        next.invalid = YES;
    else
        for (int i = 0; i < count; i++) {
            if (t[i].state != 3 && t[i].state != 4)
                continue;
            CGPoint p = CGPointMake(t[i].x, t[i].y);
            if (!(p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1)) {
                next.invalid = YES;
                break;
            }
            markContact(&next, &current, t[i].ident, p, time);
        }
    if (!next.invalid && next.count) {
        // This is a potential boundary for a drag, not a gesture classification.
        next.edgeTriple = next.count >= 3 && interior(next) < 3;
        classifyPress(&next, &current, time);
        if (next.edge == next.count || next.edgeTriple)
            next.until = time + .15;
    } else if (!next.invalid) {
        // macOS can emit a tap after the last touch frame.
        next.clickUntil = (current.count && current.clickUntil > time) ? time + .13 : current.clickUntil;
        next.until = (current.count && current.until > time) ? time + .08 : current.until;
    }
    uint64_t ending = 0;
    if (next.count && next.until > time) {
        BOOL same = current.count && current.epoch && current.until > time;
        next.epoch = same ? current.epoch : ++nextEpoch;
        if (same && current.count == 1 && next.count == 1 && current.ident == next.ident) {
            next.movingUntil = gap(current.p[0], next.p[0]) > .00012 ? time + .028 : current.movingUntil;
        }
    } else {
        if (current.count && current.epoch)
            ending = current.epoch;
        if (!next.count && next.until > time)
            next.epoch = current.epoch;
    }
    current = next;
    os_unfair_lock_unlock(&lock);
    if (ending)
        dispatch_async(dispatch_get_main_queue(), ^{
            finishEdge(ending);
        });
    return 0;
}
static Contacts readContacts(void) {
    os_unfair_lock_lock(&lock);
    Contacts c = current;
    os_unfair_lock_unlock(&lock);
    return c;
}
static CFMachPortRef tap;
static CFRunLoopSourceRef source;
static BOOL filtering, failed, includeMotion;
static int64_t suppressed, matched, unconfirmed, blockedDown, blockedMove, blockedScroll;
static BOOL isDown(CGEventType type) {
    return type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown;
}
static BOOL blockFor(Contacts c, CGEventType type, double time) {
    if (type == kCGEventScrollWheel)
        return interior(c) < 2 && (c.edge > 0 || c.clickUntil > time);
    if (type == kCGEventLeftMouseDown && c.centerTapThrough > time && !interior(c))
        return NO;
    if (isDown(type))
        return c.clickUntil > time;
    if (type == kCGEventMouseMoved && c.solo)
        return NO;
    return c.until > time;
}

static BOOL dropped[2], held[2];
static BOOL shouldDrop(CGEventType type, uint64_t from, BOOL block) {
    if (!target || from != target)
        return NO;
    if (!includeMotion && (type == kCGEventMouseMoved || type == kCGEventScrollWheel))
        return NO;
    int b =
        type == kCGEventRightMouseDown || type == kCGEventRightMouseUp || type == kCGEventRightMouseDragged;
    if (type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown) {
        held[b] = !block;
        return dropped[b] = block;
    }
    if (type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp) {
        BOOL skip = dropped[b];
        dropped[b] = held[b] = NO;
        return skip;
    }
    if (type == kCGEventLeftMouseDragged || type == kCGEventRightMouseDragged)
        return dropped[b];
    return block && !held[0] && !held[1];
}
#include "PinMotion.h"
#include "ThreeFinger.h"
#include "Scroll.h"
static CGEventRef route(CGEventType type, CGEventRef event, uint64_t from, double time, Contacts c) {
    BOOL block = blockFor(c, type, time);
    BOOL inferred = trustedMotion(c, from, type,
                                  CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) == 0, time);
    CGEventRef chosen = NULL;
    if (routeThree(type, event, &from, time, c, block, &chosen))
        return chosen;
    if (inferred) {
        from = target;
        correlated++;
    }
    if (from == target)
        matched++;
    else if (block && !from)
        unconfirmed++;
    if (from == target && type == kCGEventMouseMoved && (held[0] || held[1] || dropped[0] || dropped[1]) &&
        !(edgeDrag.active && c.count >= 3) && !anyPressed()) {
        disarmDrag();
        // Recover if macOS reassigned the up event between devices.
        memset(held, 0, sizeof held);
        memset(dropped, 0, sizeof dropped);
    }
    if (type == kCGEventScrollWheel && target && from == target && includeMotion) {
        if (!suppressWheel(c, event, time))
            return event;
        blockedScroll++;
        suppressed++;
        return NULL;
    }
    BOOL groupedMove =
        type == kCGEventMouseMoved && edgeDrag.active && dragOutside(c) && from == target && includeMotion;
    BOOL skip = groupedMove || shouldDrop(type, from, block);
    if (!skip && type != kCGEventScrollWheel)
        handoff(type, event, from);
    if (skip) {
        suppressed++;
        if (isDown(type))
            blockedDown++;
        else if (type == kCGEventMouseMoved) {
            blockedMove++;
            recordMove(c.epoch, CGEventGetLocation(event), time, groupedMove);
        } else if ((type == kCGEventLeftMouseDragged || type == kCGEventRightMouseDragged) && includeMotion) {
            // A rejected drag can continue outside the strip. Keep the pair
            // blocked until its up event and discard any accumulated travel.
            blockedMove++;
            recordMove(c.epoch ?: UINT64_MAX, CGEventGetLocation(event), time, NO);
        } else if (pin.pending && (type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp)) {
            uint64_t key = pin.epoch;
            pin.last = time;
            dispatch_async(dispatch_get_main_queue(), ^{
                finishEdge(key);
            });
        } else if (type == kCGEventScrollWheel)
            blockedScroll++;
        return NULL;
    }
    return event;
}
static CGEventRef handle(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        failed = YES;
        filtering = NO;
        return event;
    }
    if (!filtering || !event)
        return event;
    double time = now();

    Contacts c = readContacts();

    CFTypeRef hid = copyHID(event);
    uint64_t from = hid ? sender(hid) : 0;
    if (hid)
        CFRelease(hid);
    return route(type, event, from, time, c);
}
static void stopFilter(void) {
    finishEdge(pin.epoch);
    clearPin();
    disarmDrag();
    clearWheel();
    motionSource = (MotionSource){0};
    filtering = NO;
    endRebase();
    if (tap) {
        CGEventTapEnable(tap, false);
        CFMachPortInvalidate(tap);
        CFRelease(tap);
        tap = NULL;
    }
    if (source) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
        source = NULL;
    }
    memset(dropped, 0, sizeof dropped);
    memset(held, 0, sizeof held);
}
static BOOL enableFilter(void) {
#define MASK(t) CGEventMaskBit(kCGEvent##t)
    CGEventMask mask = MASK(LeftMouseDown) | MASK(LeftMouseUp) | MASK(RightMouseDown) | MASK(RightMouseUp) |
                       MASK(LeftMouseDragged) | MASK(RightMouseDragged);
    if (includeMotion)
        mask |= MASK(MouseMoved) | MASK(ScrollWheel);
    tap =
        CGEventTapCreate(kCGHIDEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask, handle, NULL);
    if (!tap)
        tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask,
                               handle, NULL);
    if (!tap)
        return NO;
    source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
    if (!source) {
        stopFilter();
        return NO;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    if (includeMotion)
        startRebase();
    filtering = YES;
    failed = NO;
    clearWheel();
    mixedScroll = passedMomentum = 0;
    linkedDrags = dragStarted = dragPaused = dragResumed = 0;
    restored = restoreError = correlated = 0;
    matched = suppressed = unconfirmed = blockedDown = blockedMove = blockedScroll = 0;
    CGEventTapEnable(tap, true);
    if (!CGEventTapIsEnabled(tap)) {
        stopFilter();
        return NO;
    }
    return YES;
}

// Resolve dynamic colors in the active drawing appearance. Storing a CGColor
// on a layer at launch leaves a stale background after a system theme switch.
@interface SettingsSurface : NSView
@end
@implementation SettingsSurface
- (BOOL)isOpaque {
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(dirty);
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
    for (NSView *child in self.subviews)
        child.needsDisplay = YES;
}
@end
@interface MapView : NSView
@end
@implementation MapView
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    NSBezierPath *outer = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 1, 1) xRadius:14 yRadius:14];
    [[NSColor.systemOrangeColor colorWithAlphaComponent:.34] setFill];
    [outer fill];
    [NSGraphicsContext saveGraphicsState];
    [outer addClip];
    NSRect inner = NSMakeRect(b.size.width * margin.left, b.size.height * margin.bottom,
                              b.size.width * (1 - margin.left - margin.right),
                              b.size.height * (1 - margin.top - margin.bottom));
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(inner);
    [NSColor.separatorColor setStroke];
    [NSBezierPath strokeRect:inner];
    Contacts c = readContacts();
    if (!c.count) {
        NSString *s = @"在外接板上轻滑，查看触点";
        NSDictionary *a = @{
            NSFontAttributeName : [NSFont systemFontOfSize:13],
            NSForegroundColorAttributeName : NSColor.secondaryLabelColor
        };
        NSSize z = [s sizeWithAttributes:a];
        [s drawAtPoint:NSMakePoint(NSMidX(b) - z.width / 2, NSMidY(b) - z.height / 2) withAttributes:a];
    }
    for (int i = 0; i < c.count; i++) {
        CGPoint p = c.p[i];
        BOOL outside = atEdge(&c, i);
        if (outside && interior(c) > 0 && !(edgeDrag.active && dragOutside(c))) {
            [[NSColor.systemOrangeColor colorWithAlphaComponent:.75] setStroke];
            NSBezierPath *ring = [NSBezierPath
                bezierPathWithOvalInRect:NSMakeRect(p.x * b.size.width - 5, p.y * b.size.height - 5, 10, 10)];
            ring.lineWidth = 1.5;
            [ring stroke];
            continue;
        }
        NSColor *color = outside ? NSColor.systemOrangeColor : NSColor.systemTealColor;
        NSRect r = NSMakeRect(p.x * b.size.width - 6, p.y * b.size.height - 6, 12, 12);
        [[color colorWithAlphaComponent:.25] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, -6, -6)] fill];
        [color setFill];
        [[NSBezierPath bezierPathWithOvalInRect:r] fill];
    }
    [NSGraphicsContext restoreGraphicsState];
    [NSColor.separatorColor setStroke];
    [outer stroke];
}
@end

#include "App.h"
