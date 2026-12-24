#import <Cocoa/Cocoa.h>
#import <assert.h>
// No events posted. Substitute an in-memory pointer and fake warp function.
static CGPoint pointer;
static unsigned warps;
static CGEventRef fakeCreate(CGEventSourceRef source) {
    CGEventRef e = CGEventCreate(source);
    if (e)
        CGEventSetLocation(e, pointer);
    return e;
}
static CGError fakeWarp(CGPoint p) {
    pointer = p;
    warps++;
    return kCGErrorSuccess;
}
static bool fakePressed(CGEventSourceStateID unused, CGMouseButton button) { return false; }
#define CGEventCreate fakeCreate
#define CGWarpMouseCursorPosition fakeWarp
#define CGEventSourceButtonState fakePressed
#define main dormantMain
#include "Guard.m"
#undef main
static PadState *const fixturePad = &pads[ExternalPad];
int main() {
    @autoreleasepool {
        fixturePad->margin = marginsFromControls(.20, .20, 0, 0);
        fixturePad->target = 101;
        fixturePad->motion = filtering = YES;
        startRebase();
        assert(localSource);
        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        CGPoint live = CGPointMake(round(CGRectGetMidX(bounds)), round(CGRectGetMidY(bounds)));
        unsigned cases = 0;
        for (int side = -1; side <= 1; side += 2)
            for (int v = -1; v <= 1; v++)
                for (int sign = 0; sign <= 1; sign++) {
                    for (int mode = 0; mode < 6; mode++) {
                        CGMouseButton b = sign ? kCGMouseButtonRight : kCGMouseButtonLeft;
                        CGEventType down = sign ? kCGEventRightMouseDown : kCGEventLeftMouseDown,
                                    up = sign ? kCGEventRightMouseUp : kCGEventLeftMouseUp;
                        CGPoint raw = CGPointMake(live.x + side * 160, live.y + v * 290);
                        pointer = live;
                        clearPin();
                        recent = (EdgePin){0};
                        warps = 0;
                        Contacts c = {.count = 1,
                                      .edge = 1,
                                      .until = now() + .15,
                                      .clickUntil = now() + .18,
                                      .epoch = 5};
                        Contacts fresh = {.count = 1};
                        CGEventRef move =
                            CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, raw, kCGMouseButtonLeft);
                        assert(!route(fixturePad, kCGEventMouseMoved, move, fixturePad->target, now(), c));
                        assert(pin.pending && lockedInterval && warps == 3 && !gap(pointer, live));
                        warps = 0;
                        CFRelease(move);
                        if (mode == 1 || mode == 2 || mode == 3)
                            finishEdge(c.epoch);
                        if (mode == 3)
                            syncTime -= 1.0;
                        if (mode == 5) {
                            pointer.x += 20;
                            finishEdge(c.epoch);
                            assert(!warps && pointer.x == live.x + 20);
                        }
                        CGPoint proposed = (mode == 2 || mode == 3) ? live : raw;
                        CGEventRef click = CGEventCreateMouseEvent(NULL, down, proposed, b);
                        uint64_t src = (mode >= 4) ? fixturePad->target + 1 : fixturePad->target;
                        CGEventSetTimestamp(click, (uint64_t)((now() - 0.015) * 1e9));
                        assert(route(fixturePad, down, click, src, now(), fresh) == click);
                        if (mode >= 4)
                            assert(!warps && gap(CGEventGetLocation(click), raw) < .01);
                        else {
                            assert(warps >= 1 && gap(pointer, live) < .01 &&
                                   gap(CGEventGetLocation(click), live) < .01);
                            assert(fixturePad->held[sign]);
                        }
                        CGEventSetType(click, up);
                        assert(route(fixturePad, up, click, src, now(), fresh) == click);
                        CFRelease(click);
                        assert(!fixturePad->held[0] && !fixturePad->held[1] && !fixturePad->dropped[0] &&
                               !fixturePad->dropped[1]);
                        assert(!lockedInterval);
                        cases++;
                    }
                }
        endRebase();
        printf("PASS %u first-click cases for both buttons and both strips, including foreign takeover. No "
               "clicks posted.\n",
               cases);
    }
}
