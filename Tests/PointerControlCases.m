// A full single-finger stroke drives both the gesture worker and Quartz tap.
// All device I/O, cursor motion, and media events are isolated in memory.
#import <Cocoa/Cocoa.h>
#include <assert.h>
static CGPoint pointer, anchor;
static int excursions, drifts, releases, leakedKeys, changes;
static CGEventRef fakePointer(CGEventSourceRef src) {
    CGEventRef e = CGEventCreate(src);
    if (e)
        CGEventSetLocation(e, pointer);
    return e;
}
static CGError captureWarp(CGPoint pt) {
    if (!CGPointEqualToPoint(pt, anchor))
        excursions++;
    pointer = pt;
    return kCGErrorSuccess;
}
static CGError pointDisplay(CGPoint pt, uint32_t cap, CGDirectDisplayID *display, uint32_t *count) {
    assert(cap && display);
    *display = 71;
    *count = 1;
    return kCGErrorSuccess;
}
#define CGGetDisplaysWithPoint pointDisplay
#define CGDisplayBounds(id) CGRectMake(0, 0, 2048, 1280)
#define CGEventCreate fakePointer
#define CGWarpMouseCursorPosition captureWarp
#define CGEventSourceButtonState(src, button) false
#include "OutputFixtures.h"
static LevelStatus openFake(LevelDevice *d, EdgeAction a) {
    if (a == AdjustVolume)
        return openVolume(d);
    d->backend = AppleBrightness;
    d->display = screen;
    d->initial = luminance;
    return LevelOK;
}
static void idle(void) {
    for (int i = 0; i < 12; i++) {
        dispatch_sync(levelQueue, ^{
                      });
        os_unfair_lock_lock(&lock);
        BOOL done = !workerScheduled;
        os_unfair_lock_unlock(&lock);
        if (done)
            return;
    }
    assert(0);
}
static void glide(PadState *ctx, EdgeSide side, BOOL protection, BOOL spill) {
    resetRouting(ctx);
    resetLevels();
    pointer = anchor = CGPointMake(300, 240);
    PadOptions options = {
        .enabled = YES, .motion = YES, .width = {12, 12, 12, 12}, .layout = {.enabled = YES, .single = YES}};
    EdgeAction action = (side == RightSide || side == TopSide) ? AdjustVolume : AdjustBrightness;
    options.layout.actions[side] = protection ? ProtectOnly : action;
    applyPadOptions(ctx, options, YES);
    Touch f = {.ident = 42, .state = 4};
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    CGEventRef move = CGEventCreateMouseEvent(source, kCGEventMouseMoved, pointer, kCGMouseButtonLeft);
    CGEventSetIntegerValueField(move, kCGEventSourceUnixProcessID, 0);
    for (int j = 0; j <= 6; j++) {
        float u = .45f + (j < 4 ? j : 6 - j) * .079f;
        if (side < 2) {
            f.x = side == LeftSide ? .04 : .96;
            f.y = u;
        } else {
            f.x = u;
            f.y = side == TopSide ? .96 : .04;
        }
        frame(ctx->device, &f, 1, 0, 0);
        idle();
        if (!j)
            continue;
        CGPoint attempted =
            CGPointMake(anchor.x + (side >= 2 ? j * 14 : 0), anchor.y + (side < 2 ? -j * 14 : 0));
        // Some systems report an intermediate location while hardware is
        // advancing the pointer even though the event itself is discarded.
        if (j == 3 && !protection)
            pointer = attempted;
        if (j == 5) {
            pointer.x = anchor.x + .4 * (attempted.x - anchor.x);
            pointer.y = anchor.y + .4 * (attempted.y - anchor.y);
        }
        CGEventSetLocation(move, attempted);
        if (dispatchInput(kCGEventMouseMoved, move, ctx->target, now()) != NULL ||
            !CGPointEqualToPoint(pointer, anchor))
            drifts++;
    }
    if (spill) {
        f.x = f.y = .5f;
        frame(ctx->device, &f, 1, 0, 0);
        if (dispatchInput(kCGEventMouseMoved, move, ctx->target, now()))
            drifts++;
    }
    uint64_t key = pin.epoch;
    CGPoint before = pointer;
    frame(ctx->device, NULL, 0, 0, 0);
    idle();
    finishEdge(key);
    if (!CGPointEqualToPoint(pointer, before) || !CGPointEqualToPoint(pointer, anchor))
        releases++;
    leakedKeys += packets;
    changes += volumeWrites + displayWrites;
    if (protection)
        assert(!packets && !volumeWrites && !displayWrites);
    else
        assert(packets || volumeWrites || displayWrites);
    f.x = f.y = .5;
    f.ident++;
    frame(ctx->device, &f, 1, 0, 0);
    CGPoint fresh = CGPointMake(anchor.x + 2, anchor.y + 1);
    CGEventSetLocation(move, fresh);
    writeDelta(move, anchor, fresh);
    assert(dispatchInput(kCGEventMouseMoved, move, ctx->target, now()) == move &&
           CGPointEqualToPoint(CGEventGetLocation(move), fresh));
    frame(ctx->device, NULL, 0, 0, 0);
    idle();
    CFRelease(move);
    CFRelease(source);
}
static void partialTravel(void) {
    const CGPoint center = {301.75, 240.25};
    for (int i = 0; i < 360; i++) {
        CGFloat angle = i * M_PI / 180.;
        CGPoint target = CGPointMake(center.x + cos(angle) * 96, center.y + sin(angle) * 96);
        for (int j = 0; j <= 100; j++) {
            CGFloat travel = 96 * j / 100.;
            CGPoint observed = CGPointMake(center.x + cos(angle) * travel, center.y + sin(angle) * travel);
            assert(onHeldPath(observed, center, target));
            // A system jump or different device off the stroke must win.
            observed.x += sin(angle) * 8;
            observed.y -= cos(angle) * 8;
            assert(!onHeldPath(observed, center, target));
        }
    }
    assert(!onHeldPath(CGPointMake(401, 340), center, center));
}
int main(void) {
    @autoreleasepool {
        partialTravel();
        filtering = YES;
        displayAPI.get = getDisplay;
        displayAPI.set = putDisplay;
        beginDevice = openFake;
        startRebase();
        for (int k = 0; k < PadCount; k++) {
            PadState *ctx = &pads[k];
            ctx->target = 101 + k;
            ctx->device = ctx;
            for (int i = 0; i < SideCount; i++) {
                glide(ctx, i, NO, NO);
                glide(ctx, i, NO, YES);
                if (k == BuiltInPad)
                    glide(ctx, i, YES, NO);
            }
        }
        silenceLevels();
        idle();
        endRebase();
        printf("20 strokes, actual writes (simulated)=%d media packets=%d out-of-place warps=%d drift=%d bad "
               "releases=%d\n",
               changes, leakedKeys, excursions, drifts, releases);
        if (!changes || leakedKeys || excursions || drifts || releases)
            return 1;
        puts("PASS steady built-in protection and one-finger brightness/volume, drift into center, lift and "
             "first fresh move");
    }
    return 0;
}
