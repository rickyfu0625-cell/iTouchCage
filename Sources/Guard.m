#import <Cocoa/Cocoa.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <IOKit/hid/IOHIDUsageTables.h>
#import <IOKit/usb/AppleUSBDefinitions.h>
#import <dlfcn.h>
#import <limits.h>
#import <os/lock.h>
#import <assert.h>
#import <time.h>
#include "EdgeSettings.h"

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
// Optional actuator support. Missing symbols never disable filtering.
typedef struct {
    CFTypeRef (*create)(uint64_t);
    IOReturn (*open)(CFTypeRef, UInt32);
    IOReturn (*actuate)(CFTypeRef, SInt32, UInt32, Float32, Float32);
    IOReturn (*close)(CFTypeRef);
} HapticAPI;
static HapticAPI actuator;
static BOOL loadAPIs(void) {
    void *lib =
        dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!lib)
        return NO;
#define GET(f, n)                                                                                            \
    do {                                                                                                     \
        if (!(f = dlsym(lib, "MT" #n)))                                                                      \
            return NO;                                                                                       \
    } while (0)
    GET(listDevices, DeviceCreateList);
    GET(service, DeviceGetService);
    GET(internal, DeviceIsBuiltIn);
    GET(regFrame, RegisterContactFrameCallback);
    GET(unregFrame, UnregisterContactFrameCallback);
    GET(startDevice, DeviceStart);
    GET(stopDevice, DeviceStop);
#undef GET
    actuator.create = dlsym(lib, "MTActuatorCreateFromDeviceID");
    actuator.open = dlsym(lib, "MTActuatorOpen");
    actuator.actuate = dlsym(lib, "MTActuatorActuate");
    actuator.close = dlsym(lib, "MTActuatorClose");
    copyHID = dlsym(RTLD_DEFAULT, "CGEventCopyIOHIDEvent");
    sender = dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID");
    return copyHID && sender;
}
static id deviceProperty(io_service_t s, CFStringRef key) {
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(s, key, NULL, 0));
}

// Bluetooth can publish a user-assigned name as Product. Identify the external
// Apple hardware and its pointing-device role without reading a personal name.
static BOOL externalTransport(io_service_t s) {
    id transport = deviceProperty(s, CFSTR(kIOHIDTransportKey));
    BOOL bluetooth = [transport isEqual:@kIOHIDTransportBluetoothValue] ||
                     [transport isEqual:@kIOHIDTransportBluetoothLowEnergyValue];
    if (!bluetooth && ![transport isEqual:@kIOHIDTransportUSBValue])
        return NO;
    // Bluetooth can report Apple's company identifier (0x004c) or its USB vendor ID.
    id vendor = deviceProperty(s, CFSTR(kIOHIDVendorIDKey));
    if (![vendor isEqual:@(kIOUSBAppleVendorID)] && !(bluetooth && [vendor isEqual:@(0x004c)]))
        return NO;
    return YES;
}
static BOOL isTrackpad(io_service_t s, PadKind kind) {
    if (!s || !IOObjectConformsTo(s, "AppleMultitouchDevice"))
        return NO;
    if (kind == ExternalPad && !externalTransport(s))
        return NO;
    // Some built-in pads use FIFO and vendor 0. Require the trackpad role,
    // even on an internal multitouch device (a Touch Bar is not a pad).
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

static double gap(CGPoint a, CGPoint b) { return hypot(a.x - b.x, a.y - b.y); }
typedef struct {
    double left, right, bottom, top;
} Margins;
enum { MaxContacts = 16 };
_Static_assert(MaxContacts <= sizeof(uint16_t) * CHAR_BIT, "Every contact needs a bit in the edge mask");
typedef struct {
    int count;
    CGPoint p[MaxContacts];
    int edge;
    BOOL invalid;
    double until, clickUntil;
    uint64_t epoch;
    double movingUntil;
    int ident;
    BOOL edgeTriple;
    double frameTime;
    int ids[MaxContacts];
    uint16_t edgeMask;
    double entered[MaxContacts], travel[MaxContacts];
    CGPoint origin[MaxContacts];
    BOOL solo, tapCandidate;
    double centerTapThrough;
    BOOL controlScroll;
    EdgeAction adjusting;
} Contacts;
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
// Match Quartz event timestamps (monotonic uptime, excluding sleep) without
// sending Foundation messages from the hardware callback on every sample.
static double now(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9; }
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
#include "EdgeGesture.h"
#include "PadState.h"
#include "Cursor.h"
#include "LevelDevice.h"
#include "LevelWorker.h"
// Classify this frame only. Preserve accepted button pairs in shouldDrop.
static int frame(void *device, Touch *t, int count, double stamp, int index) {
    PadState *ctx = NULL;
    if (device) {
        for (int i = 0; i < PadCount; i++)
            if (pads[i].device == device)
                ctx = &pads[i];
    }
    if (!ctx)
        return 0;
    double time = now();
    os_unfair_lock_lock(&lock);
    if (device != ctx->device) {
        os_unfair_lock_unlock(&lock);
        return 0;
    }
    const Contacts *prev = &ctx->contacts;
    Contacts next = {.frameTime = time};
    BOOL moved = NO;
    if (count > MaxContacts || count < 0 || (count && !t))
        next.invalid = YES;
    else
        for (int i = 0; i < count; i++) {
            if (t[i].state != 3 && t[i].state != 4)
                continue;
            CGPoint p = CGPointMake(t[i].x, t[i].y);
            if (!(p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1) || contactIndex(&next, t[i].ident) >= 0) {
                // A prefix of a corrupt frame is not a smaller, valid gesture.
                next = (Contacts){.invalid = YES, .frameTime = time};
                break;
            }
            moved |= markContact(&next, prev, t[i].ident, p, time, ctx->margin);
        }
    if (!next.invalid && next.count) {
        // This is a potential boundary for a drag, not a gesture classification.
        next.edgeTriple = next.count >= 3 && interior(next) < 3;
        classifyPress(&next, prev, time);
        if (next.edge == next.count || next.edgeTriple)
            next.until = time + .15;
    } else if (!next.invalid && !prev->invalid) {
        // macOS can emit a tap after the last touch frame.
        next.clickUntil = (prev->count && prev->clickUntil > time) ? time + .13 : prev->clickUntil;
        next.until = (prev->count && prev->until > time) ? time + .08 : prev->until;
    }
    // Observe before assigning the movement epoch: an accepted one-finger
    // control can keep ownership even if it drifts past the inner boundary.
    observeControlsLocked(ctx, &next);
    uint64_t ending = 0;
    if (next.count && next.until > time) {
        BOOL same = prev->count && prev->epoch && prev->until > time &&
                    (prev->count != 1 || next.count != 1 || prev->ident == next.ident);
        next.epoch = same ? prev->epoch : ++nextEpoch;
        if (same && prev->count == 1 && next.count == 1 && prev->ident == next.ident) {
            next.movingUntil = gap(prev->p[0], next.p[0]) > .00012 ? time + .028 : prev->movingUntil;
        }
    } else {
        if (prev->count && prev->epoch)
            ending = prev->epoch;
        if (!next.count && next.until > time)
            next.epoch = prev->epoch;
    }
    if (moved && !next.invalid)
        ctx->lastMovement = time;
    ctx->contacts = next;
    os_unfair_lock_unlock(&lock);
    if (ending)
        dispatch_async(dispatch_get_main_queue(), ^{
            finishEdge(ending);
        });
    return 0;
}
static CFMachPortRef tap;
static CFRunLoopSourceRef source;
static void (^retryFilter)(void);
static int64_t suppressed, matched, unconfirmed, blockedDown, blockedMove, blockedScroll;
static BOOL isDown(CGEventType type) {
    return type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown;
}
static BOOL blockFor(Contacts c, CGEventType type, double time) {
    if (c.invalid)
        return NO;
    if (type == kCGEventScrollWheel)
        return c.controlScroll || (interior(c) < 2 && (c.edge > 0 || c.clickUntil > time));
    if (type == kCGEventLeftMouseDown && c.centerTapThrough > time && !interior(c))
        return NO;
    if (isDown(type))
        return c.clickUntil > time;
    if (type == kCGEventMouseMoved && c.solo)
        return NO;
    return c.until > time;
}

static BOOL shouldDrop(PadState *ctx, CGEventType type, uint64_t from, BOOL block) {
    if (!ctx->target || from != ctx->target)
        return NO;
    if (!ctx->motion && (type == kCGEventMouseMoved || type == kCGEventScrollWheel))
        return NO;
    int b =
        type == kCGEventRightMouseDown || type == kCGEventRightMouseUp || type == kCGEventRightMouseDragged;
    if (type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown) {
        ctx->held[b] = !block;
        return ctx->dropped[b] = block;
    }
    if (type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp) {
        BOOL skip = ctx->dropped[b];
        ctx->dropped[b] = ctx->held[b] = NO;
        return skip;
    }
    if (type == kCGEventLeftMouseDragged || type == kCGEventRightMouseDragged)
        return ctx->dropped[b];
    return block && !ctx->held[0] && !ctx->held[1];
}
#include "PinMotion.h"
#include "ThreeFinger.h"
#include "Scroll.h"
static CGEventRef route(PadState *ctx, CGEventType type, CGEventRef event, uint64_t from, double time,
                        Contacts c) {
    BOOL block = blockFor(c, type, time);
    BOOL inferred = trustedMotion(ctx, c, from, type,
                                  CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) == 0, time);
    CGEventRef chosen = NULL;
    if (routeThree(ctx, type, event, &from, time, c, block, &chosen))
        return chosen;
    if (inferred) {
        from = ctx->target;
        correlated++;
    }
    if (from == ctx->target)
        matched++;
    else if (block && !from)
        unconfirmed++;
    if (from == ctx->target && type == kCGEventMouseMoved &&
        (ctx->held[0] || ctx->held[1] || ctx->dropped[0] || ctx->dropped[1]) &&
        !(ctx->drag.active && c.count >= 3) && !anyPressed()) {
        disarmDrag(ctx);
        // Recover if macOS reassigned the up event between devices.
        memset(ctx->held, 0, sizeof ctx->held);
        memset(ctx->dropped, 0, sizeof ctx->dropped);
    }
    if (type == kCGEventScrollWheel && ctx->target && from == ctx->target && ctx->motion) {
        if (!suppressWheel(ctx, c, event, time))
            return event;
        blockedScroll++;
        suppressed++;
        return NULL;
    }
    BOOL groupedMove = type == kCGEventMouseMoved && ctx->drag.active && dragOutside(ctx, c) &&
                       from == ctx->target && ctx->motion;
    BOOL skip = groupedMove || shouldDrop(ctx, type, from, block);
    if (!skip && type != kCGEventScrollWheel)
        handoff(ctx, type, event, from);
    if (skip) {
        suppressed++;
        if (isDown(type))
            blockedDown++;
        else if (type == kCGEventMouseMoved) {
            blockedMove++;
            BOOL fixed = !groupedMove && c.count <= 1 &&
                         (ctx == &pads[BuiltInPad] || (ctx->layout.enabled && ctx->layout.single));
            recordMove(ctx, c.epoch, CGEventGetLocation(event), time, groupedMove, fixed);
        } else if ((type == kCGEventLeftMouseDragged || type == kCGEventRightMouseDragged) && ctx->motion) {
            // A rejected drag can continue outside the strip. Keep the pair
            // blocked until its up event and discard any accumulated travel.
            blockedMove++;
            recordMove(ctx, c.epoch ?: UINT64_MAX, CGEventGetLocation(event), time, NO, NO);
        } else if (cursorOwner == ctx && pin.pending &&
                   (type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp)) {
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
// Use the source reported by HID first. Only continue a previously verified
// anonymous sequence. Never choose a pad based on a UI selection or proximity.
static CGEventRef dispatchInput(CGEventType type, CGEventRef event, uint64_t from, double time) {
    PadState *ctx = NULL;
    if (from) {
        for (int i = 0; i < PadCount; i++)
            if (pads[i].target == from)
                ctx = &pads[i];
    } else if (type == kCGEventLeftMouseDragged || type == kCGEventLeftMouseUp) {
        for (int i = 0; i < PadCount; i++) {
            if (!pads[i].enabled || !pads[i].drag.active)
                continue;
            if (ctx) {
                ctx = NULL;
                break;
            }
            ctx = &pads[i];
        }
    } else if (type == kCGEventMouseMoved && lastMotionPad && motionSource.active) {
        ctx = lastMotionPad;
        // Another pad is being touched. An anonymous move could belong to it.
        PadState *peer = ctx == &pads[ExternalPad] ? &pads[BuiltInPad] : &pads[ExternalPad];
        Contacts other = readContacts(peer);
        if (other.count && time - other.frameTime < .085)
            ctx = NULL;
    }
    if (type != kCGEventMouseMoved || ctx != lastMotionPad)
        motionSource = (MotionSource){0};
    lastMotionPad = type == kCGEventMouseMoved ? ctx : NULL;
    if (!ctx || !ctx->enabled || !ctx->target) {
        if (type != kCGEventScrollWheel)
            forgetCursor();
        return event;
    }
    if (cursorOwner && cursorOwner != ctx && type != kCGEventScrollWheel)
        forgetCursor();
    return route(ctx, type, event, from, time, currentContacts(ctx, time));
}
static CGEventRef handle(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        silenceLevels();
        filtering = NO;
        forgetCursor();
        if (!failed && retryFilter)
            dispatch_async(dispatch_get_main_queue(), retryFilter);
        failed = YES;
        return event;
    }
    if (!filtering || !event)
        return event;
    double time = now();

    CFTypeRef hid = copyHID(event);
    uint64_t from = hid ? sender(hid) : 0;
    if (hid)
        CFRelease(hid);
    return dispatchInput(type, event, from, time);
}
static void resetRouting(PadState *ctx) {
    if (ctx == cursorOwner)
        forgetCursor();
    if (ctx == lastMotionPad) {
        lastMotionPad = NULL;
        motionSource = (MotionSource){0};
    }
    disarmDrag(ctx);
    clearWheel(ctx);
    memset(ctx->held, 0, sizeof ctx->held);
    memset(ctx->dropped, 0, sizeof ctx->dropped);
}
static void stopFilter(void) {
    silenceLevels();
    finishEdge(pin.epoch);
    for (int i = 0; i < PadCount; i++)
        resetRouting(&pads[i]);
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
}
static BOOL enableFilter(void) {
#define MASK(t) CGEventMaskBit(kCGEvent##t)
    CGEventMask mask = MASK(LeftMouseDown) | MASK(LeftMouseUp) | MASK(RightMouseDown) | MASK(RightMouseUp) |
                       MASK(LeftMouseDragged) | MASK(RightMouseDragged);
    if (includeMotion)
        mask |= MASK(MouseMoved) | MASK(ScrollWheel);
#undef MASK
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
#include "Devices.h"
#include "EdgeStyle.h"
#include "LevelHUD.h"
@interface SettingsSurface : NSView
@end
@implementation SettingsSurface
- (BOOL)isOpaque {
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    [[[NSGradient alloc] initWithStartingColor:tone(0x1a2029, 0xf7f9fc)
                                   endingColor:tone(0x11161e, 0xebeff5)] drawInRect:self.bounds angle:-75];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
    for (NSView *child in self.subviews)
        child.needsDisplay = YES;
}
@end
#include "Map.h"
#include "App.h"
