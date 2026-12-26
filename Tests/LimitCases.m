// Exercise the physical gesture path through the worker, App feedback and
// haptic gate. A deterministic clock and device doubles leave the Mac alone.
#import <Cocoa/Cocoa.h>
#import <time.h>
static _Atomic(uint64_t) tick = 10 * NSEC_PER_SEC;
#define clock_gettime_nsec_np(which) tick
#include "OutputFixtures.h"
#include "LevelWorkerFixture.h"

static PadState *pad;
static EdgeAction action;
static int fingers, messages, changes;
static LevelStatus lastStatus;

@interface TestPanel : LevelHUD
@end
@implementation TestPanel
- (void)present:(EdgeAction)a status:(LevelStatus)state value:(double)value {
    assert(NSThread.isMainThread && a == action && unitLevel(value));
    if (state != LevelOK)
        assert(levelMessage(a, state).length);
    lastStatus = state;
    messages++;
}
@end
@interface App (LimitTests)
- (void)captureFeedback;
@end
@implementation App (LimitTests)
- (void)captureFeedback {
    levelPanel = [TestPanel new];
    for (int i = 0; i < PadCount; i++)
        configs[i].layout.enabled = YES;
    levelFeedback = ^(LevelRequest r, LevelStatus state, double value, BOOL native, BOOL changed) {
        assert(r.owner == pad && r.action == action);
        if (isLevelLimit(state))
            assert(!native && !changed);
        changes += changed;
        [self feedback:r status:state value:value native:native changed:changed];
    };
}
@end
static void tapOnce(void) {
    assert(NSThread.isMainThread);
    pulses++;
}
static BOOL noIndicator(EdgeAction a, double value) { return NO; }
static LevelStatus openFixture(LevelDevice *d, EdgeAction a) {
    if (a == AdjustVolume)
        return openVolume(d);
    d->display = screen;
    d->backend = AppleBrightness;
    d->initial = luminance;
    return LevelOK;
}
static void drain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        done = YES;
    });
    for (int i = 0; !done && i < 100; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .01, true);
    assert(done);
}
static void point(float y) {
    tick += 50 * NSEC_PER_MSEC;
    float x = action == AdjustVolume ? .995f : .005f;
    Touch t[] = {{.ident = 1, .state = 4, .x = x, .y = y}, {.ident = 2, .state = 4, .x = x, .y = y + .10f}};
    frame(pad, t, fingers, 0, 0);
    settleLevels();
}
static void begin(PadKind k, int count, EdgeAction a, float initial, BOOL silent, BOOL haptics) {
    resetLevels();
    pulses = changes = messages = 0;
    lastStatus = LevelOK;
    volume = luminance = initial;
    muted = silent;
    action = a;
    fingers = count;
    pad = &pads[k];
    pad->device = pad;
    pad->target = k + 100;
    pad->canPulse = YES;
    PadOptions config = {.enabled = YES, .motion = YES, .width = {1, 1}};
    config.layout = (EdgeLayout){.enabled = YES,
                                 .single = count == 1,
                                 .haptics = haptics,
                                 .actions = {AdjustBrightness, AdjustVolume}};
    applyPadOptions(pad, config, YES);
    point(.45f);
    drain();
    assert(!changes && !pulses && !messages);
}
static void lift(void) {
    frame(pad, NULL, 0, 0, 0);
    settleLevels();
    drain();
    assert(!liveStroke && !session.id);
}
static void noWrites(void) { assert(!volumeWrites && !muteWrites && !displayWrites && !packets); }
static void push(PadKind k, int count, EdgeAction a, int direction) {
    begin(k, count, a, direction > 0 ? 1 : 0, NO, YES);
    float d = direction * .08f;
    point(.45f + d);
    drain();
    assert(lastStatus == (direction > 0 ? LevelMaximum : LevelMinimum));
    NSString *message = levelMessage(a, lastStatus);
    assert([message containsString:actionName(a)] &&
           [message containsString:direction > 0 ? @"上限" : @"下限"]);
    assert(messages == 1 && pulses == 1 && !changes && !session.reported);
    point(.45f + 2 * d);
    point(.45f + 3 * d);
    drain();
    assert(messages == 1 && pulses == 1);
    // Stationary frames, then a deliberate second push without lifting.
    for (int i = 0; i < 7; i++)
        point(.45f + 3 * d);
    point(.45f + 4 * d);
    drain();
    assert(messages == 2 && pulses == 2 && !changes);
    noWrites();
    point(.45f + 3 * d);
    drain();
    assert(pulses == 3 && changes == 1 && session.value > 0 && session.value < 1);
    lift();
}
static void limits(void) {
    // Volume reaches zero through a native key, then stays muted on a further
    // downward swipe. Reversing raises it at the existing quiet starting level.
    begin(BuiltInPad, 2, AdjustVolume, .0625f, NO, YES);
    point(.37f);
    drain();
    assert(pulses == 1 && changes == 1 && !messages && muted && packets == 2);
    point(.29f);
    drain();
    assert(lastStatus == LevelMinimum && messages == 1 && pulses == 2 && changes == 1 && muted);
    assert(!volumeWrites && !muteWrites && packets == 2);
    point(.37f);
    drain();
    assert(pulses == 3 && changes == 2 && !muted && volume == .05f && lastStatus == LevelOK);
    lift();

    begin(BuiltInPad, 1, AdjustVolume, .85f, YES, YES);
    point(.37f);
    drain();
    assert(lastStatus == LevelMinimum && pulses == 1 && muted && volume == .85f);
    noWrites();
    lift();

    begin(BuiltInPad, 1, AdjustBrightness, .03f, NO, NO);
    point(.37f);
    drain();
    assert(lastStatus == LevelMinimum && messages == 1 && !pulses);
    noWrites();
    lift();

    begin(BuiltInPad, 2, AdjustVolume, 0, NO, YES);
    muted = YES; // A delayed hardware mute flag must not cancel the next upward step.
    point(.37f);
    drain();
    assert(lastStatus == LevelMinimum && pulses == 1 && session.device.muted);
    noWrites();
    point(.45f);
    drain();
    assert(volume == .05f && !muted && !packets && pulses == 2);
    lift();

    begin(BuiltInPad, 1, AdjustBrightness, .06f, NO, YES);
    point(.37f);
    drain();
    assert(luminance == .03f && changes == 1 && pulses == 1);
    point(.29f);
    drain();
    assert(lastStatus == LevelMinimum && displayWrites == 1 && pulses == 2 && changes == 1);
    lift();

    LevelDevice monitor = {.backend = ExternalBrightness, .maximum = 25};
    assert(deviceLevel(&monitor, minimumLevel(AdjustBrightness)) == .04);
    assert(deviceLevel(&monitor, strokeBound(AdjustBrightness, .04, -1)) == .04);

    begin(ExternalPad, 1, AdjustVolume, .5f, NO, YES);
    for (int i = 1; i <= 4; i++) {
        point(.45f + i * .08f);
        drain();
    }
    assert(lastStatus == StrokeLimit && pulses == 4 && changes == 3 && volumeWrites == 3);
    assert(volume == .68f && [levelMessage(action, lastStatus) containsString:@"抬手"]);
    lift();
}
static void invalidation(void) {
    for (int i = 0; i < 3; i++) {
        begin(BuiltInPad, 2, AdjustVolume, 1, NO, YES);
        if (i == 0)
            output++;
        else if (i == 1)
            volume = .2f;
        else
            readFailure = YES;
        point(.53f);
        drain();
        assert(lastStatus == (i == 0 ? OutputChanged : i == 1 ? LevelChanged : LevelFailed));
        assert(!pulses && !changes && messages == 1);
        noWrites();
        lift();
    }
    begin(BuiltInPad, 1, AdjustVolume, 1, NO, YES);
    point(.53f);
    point(.45f);
    drain();
    assert(pulses == 1 && messages == 1 && changes == 1 && lastStatus == LevelOK);
    lift();
    begin(BuiltInPad, 1, AdjustVolume, 1, NO, YES);
    point(.53f);
    lift();
    assert(messages == 1 && !pulses && lastStatus == LevelMaximum);
    begin(BuiltInPad, 1, AdjustVolume, 1, NO, YES);
    point(.53f);
    silenceLevels();
    lift();
    assert(!messages && !pulses);
}
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        filtering = YES;
        beginDevice = openFixture;
        performPulse = tapOnce;
        directIndicator = noIndicator;
        displayAPI.get = getDisplay;
        displayAPI.set = putDisplay;
        [[App new] captureFeedback];
        for (int k = 0; k < PadCount; k++)
            for (int count = 1; count <= 2; count++)
                for (int a = AdjustBrightness; a <= AdjustVolume; a++)
                    for (int d = -1; d <= 1; d += 2)
                        push(k, count, a, d);
        limits();
        invalidation();
        levelFeedback = nil;
        puts("PASS 16 endpoint gestures, one tap per push, reversal, quiet mute, stroke caps, stale "
             "feedback and disabled haptics. No physical output.");
    }
    return 0;
}
