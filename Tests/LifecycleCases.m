// Verify the controller without using a real event tap, changing permissions
// or connecting to live hardware. The test port is local to this process.
#import <Cocoa/Cocoa.h>
#import <assert.h>
static BOOL trusted, listening, failCreation;
static int openedTaps;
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
#define AXIsProcessTrusted() trusted
#define main appMain
#include "Guard.m"
#undef main

@interface App (Lifecycle)
- (void)verify;
@end
@implementation App (Lifecycle)
- (void)verify {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *sample = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self buildSettingsWithDefaults:sample];
    loaded = started = YES;
    [self reconcile];
    assert(!filtering && !tap && !grant.hidden && !authorized);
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
    [self toggle:nil];
    assert(!wanted && !filtering && !tap && !listening && !inner->layout.enabled && !run.hidden);
    assert(![sample boolForKey:@"Enabled"] && readOptions(sample, ExternalPad).enabled);
    [self toggle:nil];
    assert(wanted && tap && filtering && listening && inner->layout.enabled && !ext->layout.enabled);
    handle(NULL, kCGEventTapDisabledByTimeout, NULL, NULL);
    assert(!filtering && failed && !inner->layout.enabled);
    [self reconcile];
    assert(tap && filtering && !failed && inner->layout.enabled);
    trusted = NO;
    [self reconcile];
    assert(!filtering && !tap && !listening && !inner->layout.enabled && !grant.hidden);
    failCreation = trusted = YES;
    [self reconcile];
    assert(!tap && !filtering && problem && retryAt > now());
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
