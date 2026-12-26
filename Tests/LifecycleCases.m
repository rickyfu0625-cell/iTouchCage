// Verify the controller without using a real event tap, changing permissions
// or connecting to live hardware. The test port is local to this process.
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#import <assert.h>
static BOOL trusted, listening, failCreation;
static int openedTaps, retries, permissionChecks;
static CGEventMask maskInUse;
static void discard(CFMachPortRef p, void *m, CFIndex size, void *info) { assert(0); }
static CFMachPortRef testTap(CGEventTapLocation loc, CGEventTapPlacement place, CGEventTapOptions options,
                             CGEventMask mask, CGEventTapCallBack callback, void *user) {
    assert(loc == kCGHIDEventTap || loc == kCGSessionEventTap);
    assert(callback && place == kCGHeadInsertEventTap && options == kCGEventTapOptionDefault && !user);
    assert(!(mask & (CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp))));
    if (failCreation)
        return NULL;
    maskInUse = mask;
    openedTaps++;
    CFMachPortContext c = {0};
    return CFMachPortCreate(kCFAllocatorDefault, discard, &c, NULL);
}
#define CGEventTapCreate testTap
#define CGEventTapEnable(port, value) (listening = (value))
#define CGEventTapIsEnabled(port) (listening)
#define AXIsProcessTrusted() (permissionChecks++, trusted)
#define AXIsProcessTrustedWithOptions(opts) abort()
#define CGPreflightPostEventAccess() (permissionChecks++, trusted)
#define CGRequestPostEventAccess() abort()
#define main appMain
#include "Guard.m"
#undef main

// Count explicit redraw requests. An offscreen NSView can remain dirty until
// its window is displayed even after setNeedsDisplay:NO.
@interface PreviewSpy : MapView
@property int requests;
@end
@implementation PreviewSpy
- (void)setNeedsDisplay:(BOOL)needed {
    if (needed)
        _requests++;
    [super setNeedsDisplay:needed];
}
@end

@interface App (Lifecycle)
- (void)verify;
@end
@implementation App (Lifecycle)
- (void)verify {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *sample = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self buildSettingsWithDefaults:sample];
    loaded = started = YES;
    [self startTimers];
    assert(healthTimer.valid && healthTimer.timeInterval == 1 && !previewTimer);
    [self setPreviewRunning:YES];
    NSTimer *initial = previewTimer;
    [self setPreviewRunning:YES];
    assert(initial.valid && initial.timeInterval == .05 && initial == previewTimer);
    [self windowDidMiniaturize:[NSNotification notificationWithName:NSWindowDidMiniaturizeNotification
                                                             object:win]];
    assert(!initial.valid && !previewTimer && healthTimer.valid);
    [self setPreviewRunning:YES];
    [self windowWillClose:[NSNotification notificationWithName:NSWindowWillCloseNotification object:win]];
    assert(!previewTimer && healthTimer.valid);
    [self stopTimers];
    assert(!healthTimer && !previewTimer);
    [self reconcile];
    assert(!filtering && !tap && !grant.hidden && !authorized);
    int checks = permissionChecks;
    assert(checks);
    for (int k = 0; k < PadCount; k++) {
        configs[k].width[0] = configs[k].width[1] = 0;
    }
    [self reconcile];
    assert(!filtering && !tap && grant.hidden && [status containsString:@"0%"] && permissionChecks == checks);
    for (int k = 0; k < PadCount; k++)
        configs[k] = readOptions(sample, k);
    loaded = NO;
    [self reconcile];
    assert(!filtering && grant.hidden && [status isEqualToString:@"系统接口不可用"]);
    loaded = YES;
    trusted = YES;
    [self reconcile];
    assert(!filtering && !tap && grant.hidden && !problem);
    PadState *ext = &pads[ExternalPad], *inner = &pads[BuiltInPad];
    inner->device = inner;
    inner->target = 200;
    [self reconcile];
    assert(filtering && tap && listening && openedTaps == 1 && inner->layout.enabled);
    assert(!ext->layout.enabled && [map.notice containsString:@"未连接"]);
    assert(maskInUse & CGEventMaskBit(kCGEventScrollWheel));
    [self selectPad:BuiltInPad];
    assert(!map.notice && !problem && [status isEqual:@"正在过滤"]);
    // Identical positions in a new hardware frame need no new paint. A
    // missing lift must still clear both the position and the status text.
    [self startTimers];
    [self setPreviewRunning:YES];
    MapView *original = map;
    PreviewSpy *preview = [PreviewSpy new];
    map = preview;
    Touch center = {.ident = 21, .state = 4, .x = .4f, .y = .5f};
    frame(inner, &center, 1, 0, 0);
    [self refreshPreview:nil];
    assert(drawnCount == 1 && lastArea == 1 && preview.requests);
    preview.requests = 0;
    frame(inner, &center, 1, 0, 0);
    [self refreshPreview:nil];
    assert(!preview.requests);
    center.x = .6f;
    frame(inner, &center, 1, 0, 0);
    [self refreshPreview:nil];
    assert(preview.requests == 1 && drawnPoints[0].x == center.x);
    preview.requests = 0;
    inner->contacts.frameTime -= 3;
    [self refreshPreview:nil];
    assert(!drawnCount && !lastArea && preview.requests);
    map = original;
    frame(inner, NULL, 0, 0, 0);
    [self stopTimers];
    ext->device = ext;
    ext->target = 100;
    [self reconcile];
    assert(ext->layout.enabled && inner->layout.enabled && openedTaps == 1);
    [padSwitch performClick:nil];
    assert(!inner->enabled && !inner->layout.enabled && ext->layout.enabled && tap && filtering);
    [self selectPad:ExternalPad];
    [padSwitch performClick:nil];
    assert(!tap && !filtering && !listening && !ext->enabled && !inner->enabled && wanted);
    [padSwitch performClick:nil];
    assert(filtering && ext->enabled && !inner->enabled && tap && listening && openedTaps == 2);
    configs[0].motion = NO;
    [self savePad:ExternalPad];
    assert(tap && filtering && !ext->layout.enabled && !includeMotion);
    assert(!(maskInUse & CGEventMaskBit(kCGEventMouseMoved)));
    configs[1].enabled = YES;
    [self savePad:BuiltInPad];
    assert(filtering && listening && openedTaps == 4 && includeMotion && inner->layout.enabled);
    checks = permissionChecks;
    [self toggle:nil];
    assert(!wanted && !filtering && !tap && !listening && !inner->layout.enabled && !run.hidden);
    assert(permissionChecks == checks);
    assert(![sample boolForKey:@"Enabled"] && readOptions(sample, ExternalPad).enabled);
    [self toggle:nil];
    assert(wanted && tap && filtering && listening && inner->layout.enabled && !ext->layout.enabled);
    retryFilter = ^{
        retries++;
    };
    handle(NULL, kCGEventTapDisabledByTimeout, NULL, NULL);
    handle(NULL, kCGEventTapDisabledByUserInput, NULL, NULL);
    assert(!filtering && failed && !inner->layout.enabled);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, .02, false);
    assert(retries == 1);
    retryFilter = nil;
    [self reconcile];
    assert(tap && filtering && !failed && inner->layout.enabled);
    trusted = NO;
    [self reconcile];
    assert(!filtering && !tap && !listening && !inner->layout.enabled && !grant.hidden);
    failCreation = trusted = YES;
    [self reconcile];
    assert(!tap && !filtering && problem && retryAt > now());
    [self reconcile];
    assert(problem && !tap && retryAt > now());
    failCreation = NO;
    retryAt = 0;
    [self reconcile];
    assert(tap && filtering && !problem && grant.hidden && !retryAt);
    inner->device = ext->device = NULL;
    inner->target = ext->target = 0;
    [self reconcile];
    assert(!filtering && !listening && !tap && !problem);
    [sample removePersistentDomainForName:suite];
}
@end
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        [[App new] verify];
        puts("PASS isolated app startup, device and global switches, tap mask, timeout, revoke, retry and "
             "recovery");
    }
    return 0;
}
