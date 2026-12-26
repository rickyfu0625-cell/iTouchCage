#import <Cocoa/Cocoa.h>
#import <assert.h>
// No events posted. Substitute an in-memory pointer and fake warp function.
static CGPoint pointer;
static unsigned warps;
static BOOL fakeHeld;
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
static bool fakePressed(CGEventSourceStateID unused, CGMouseButton button) { return button == 0 && fakeHeld; }
#define CGEventCreate fakeCreate
#define CGWarpMouseCursorPosition fakeWarp
#define CGEventSourceButtonState fakePressed
#define main dormantMain
#include "Guard.m"
#undef main

static PadState *const ext = &pads[ExternalPad], *const inner = &pads[BuiltInPad];
static void touch(PadState *p, int count, float x) {
    Touch points[] = {{.state = 4, .ident = 1, .x = x, .y = .5},
                      {.state = 4, .ident = 2, .x = x + .02, .y = .65},
                      {.state = 4, .ident = 3, .x = .63, .y = .47}};
    frame(p->device, points, count, 0, 0);
}
static void releaseAll(void) {
    for (int k = 0; k < PadCount; k++) {
        touch(&pads[k], 0, 0);
        resetRouting(&pads[k]);
    }
}
static PadOptions options(int width) {
    return (PadOptions){.enabled = YES, .motion = YES, .width = {width, width, 0, 0}};
}
static CGEventRef mouse;
static BOOL passed(CGEventType t, uint64_t source) {
    CGEventSetType(mouse, t);
    CGEventSetLocation(mouse, CGPointMake(pointer.x + 9, pointer.y + 6));
    return dispatchInput(t, mouse, source, now()) != NULL;
}
static BOOL scroll(uint64_t source, int phase, int inertia) {
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, 9);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, inertia);
    BOOL pass = dispatchInput(kCGEventScrollWheel, e, source, now()) == e;
    CFRelease(e);
    return pass;
}
static void cross(PadState *a, PadState *b) {
    releaseAll();
    touch(a, 1, .04);
    touch(b, 1, .50);
    assert(!passed(kCGEventMouseMoved, a->target) && pin.pending && cursorOwner == a);
    uint64_t old = pin.epoch;
    unsigned before = warps;
    assert(passed(kCGEventMouseMoved, b->target) && !pin.pending && !lockedInterval);
    finishEdge(old);
    assert(warps == before && !cursorOwner);
    assert(!passed(kCGEventLeftMouseDown, a->target) && a->dropped[0]);
    assert(passed(kCGEventLeftMouseDown, b->target) && b->held[0]);
    assert(!passed(kCGEventLeftMouseDragged, a->target));
    assert(passed(kCGEventLeftMouseDragged, b->target));
    assert(!passed(kCGEventLeftMouseUp, a->target) && b->held[0]);
    assert(passed(kCGEventLeftMouseUp, b->target));
    assert(passed(kCGEventMouseMoved, 5555));
    assert(passed(kCGEventLeftMouseDown, 0) && passed(kCGEventLeftMouseUp, 0));
    touch(a, 2, .03);
    touch(b, 2, .44);
    assert(!scroll(a->target, kCGScrollPhaseBegan, 0));
    assert(scroll(b->target, kCGScrollPhaseBegan, 0));
    assert(scroll(5555, kCGScrollPhaseChanged, 0) && scroll(0, kCGScrollPhaseChanged, 0));
    assert(!scroll(a->target, kCGScrollPhaseChanged, 0));
    assert(scroll(b->target, kCGScrollPhaseChanged, 0));
    assert(b->wheel.allowed && !a->wheel.allowed);
    touch(a, 0, 0);
    touch(b, 0, 0);
    assert(scroll(b->target, kCGScrollPhaseEnded, 0) && !scroll(a->target, kCGScrollPhaseEnded, 0));
    assert(!scroll(a->target, 0, kCGMomentumScrollPhaseBegin) &&
           scroll(b->target, 0, kCGMomentumScrollPhaseBegin));
    assert(scroll(b->target, 0, kCGMomentumScrollPhaseEnd) &&
           !scroll(a->target, 0, kCGMomentumScrollPhaseEnd));
    assert(!a->wheel.valid && !b->wheel.valid);

    touch(a, 1, .03);
    touch(a, 1, .04);
    assert(!passed(kCGEventMouseMoved, a->target) && !passed(kCGEventMouseMoved, 0));
    touch(b, 1, .45);
    assert(passed(kCGEventMouseMoved, 0)); // ambiguous sender
    touch(b, 1, .03);
    assert(!passed(kCGEventMouseMoved, b->target) && pin.pending && cursorOwner == b);
    assert(passed(kCGEventMouseMoved, 9999) && !pin.pending && !lockedInterval);
    assert(passed(kCGEventMouseMoved, 0));
    // A foreign mouse and the other pad do not inherit a withheld drag.
    releaseAll();
    touch(a, 3, .035);
    touch(b, 1, .56);
    assert(!passed(kCGEventLeftMouseDown, a->target) && a->drag.active && a->drag.paused);
    assert(passed(kCGEventLeftMouseDragged, b->target) && !b->drag.active);
    assert(passed(kCGEventLeftMouseDragged, 9999));
    assert(!passed(kCGEventLeftMouseDragged, 0));
    touch(a, 3, .45);
    assert(passed(kCGEventLeftMouseDragged, 0) && CGEventGetType(mouse) == kCGEventLeftMouseDown);
    touch(a, 3, .04);
    assert(!passed(kCGEventLeftMouseDragged, 0) && a->drag.paused);
    touch(a, 3, .44);
    assert(passed(kCGEventLeftMouseDragged, 0) && !a->drag.paused);
    assert(passed(kCGEventLeftMouseUp, a->target) && !a->drag.active);
    assert(!b->drag.active && !b->held[0] && !b->dropped[0]);
    // Ambiguous anonymous drags must pass through unchanged.
    touch(a, 3, .03);
    touch(b, 3, .03);
    assert(!passed(kCGEventLeftMouseDown, a->target) && !passed(kCGEventLeftMouseDown, b->target));
    assert(passed(kCGEventLeftMouseDragged, 0) && CGEventGetType(mouse) == kCGEventLeftMouseDragged);
    assert(!passed(kCGEventLeftMouseUp, a->target) && !passed(kCGEventLeftMouseUp, b->target));
}
static void interruptedInput(void) {
    releaseAll();
    Touch broken[] = {{.state = 4, .ident = 1, .x = .05, .y = .3},
                      {.state = 4, .ident = 2, .x = NAN, .y = .6}};
    for (int i = 0; i < 2; i++) {
        frame(ext->device, broken, 2, 0, 0);
        Contacts c = readContacts(ext);
        assert(c.invalid && !c.count && !c.edge && !c.epoch);
        assert(passed(kCGEventMouseMoved, ext->target));
        assert(scroll(ext->target, kCGScrollPhaseBegan, 0) && !ext->wheel.valid);
        broken[1] = broken[0]; // Duplicate live identities are ambiguous too.
    }
    touch(ext, 1, .05);
    uint64_t first = readContacts(ext).epoch;
    broken[0].ident = 3;
    frame(ext->device, broken, 1, 0, 0);
    assert(first && readContacts(ext).epoch != first);
    assert(!passed(kCGEventLeftMouseDown, ext->target));
    assert(!scroll(ext->target, kCGScrollPhaseBegan, 0));
    ext->contacts.frameTime -= 3; // no lift delivered after the device stalled
    assert(scroll(ext->target, kCGScrollPhaseBegan, 0) && !ext->wheel.valid);
    assert(!passed(kCGEventLeftMouseUp, ext->target));
    assert(passed(kCGEventLeftMouseDown, ext->target));
    assert(passed(kCGEventLeftMouseUp, ext->target));
    releaseAll();
}
static void switches(void) {
    releaseAll();
    touch(ext, 1, .12);
    touch(inner, 1, .12);
    assert(readContacts(ext).edge == 1 && readContacts(inner).edge == 0);
    assert(!passed(kCGEventMouseMoved, ext->target) && passed(kCGEventMouseMoved, inner->target));
    touch(inner, 1, .02);
    PadOptions p = options(10);
    p.enabled = NO;
    applyPadOptions(inner, p, YES);
    assert(passed(kCGEventMouseMoved, inner->target) && passed(kCGEventLeftMouseDown, inner->target));
    assert(scroll(inner->target, kCGScrollPhaseBegan, 0));
    assert(!passed(kCGEventMouseMoved, ext->target) && ext->enabled && ext->motion);
    p.enabled = YES;
    p.motion = NO;
    applyPadOptions(inner, p, YES);
    touch(inner, 1, .02);
    assert(passed(kCGEventMouseMoved, inner->target) && scroll(inner->target, kCGScrollPhaseBegan, 0));
    assert(!passed(kCGEventLeftMouseDown, inner->target) && !passed(kCGEventLeftMouseUp, inner->target));
    assert(!passed(kCGEventMouseMoved, ext->target));
    applyPadOptions(inner, options(0), YES);
    assert(!inner->enabled && !readContacts(inner).edge && passed(kCGEventMouseMoved, inner->target));
    assert(!passed(kCGEventMouseMoved, ext->target));
    applyPadOptions(inner, options(10), YES);
    assert(inner->enabled && inner->motion);
    touch(inner, 1, .02);
    assert(!passed(kCGEventMouseMoved, inner->target));
    Contacts original = readContacts(inner);
    frame((void *)0x9999, NULL, 0, 0, 0);
    assert(readContacts(inner).frameTime == original.frameTime);
    assert(readContacts(inner).epoch && readContacts(ext).epoch &&
           readContacts(inner).epoch != readContacts(ext).epoch);
}
int main(void) {
    @autoreleasepool {
        ext->target = 111;
        inner->target = 222;
        ext->device = (void *)0x111;
        inner->device = (void *)0x222;
        applyPadOptions(ext, options(20), YES);
        applyPadOptions(inner, options(10), YES);
        CGRect rect = CGDisplayBounds(CGMainDisplayID());
        pointer = CGPointMake(round(CGRectGetMidX(rect)), round(CGRectGetMidY(rect)));
        CGEventSourceRef hid = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        mouse = CGEventCreateMouseEvent(hid, kCGEventMouseMoved, pointer, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(mouse, kCGEventSourceUnixProcessID, 0);
        CGEventSetIntegerValueField(mouse, kCGMouseEventSubtype, 3);
        filtering = YES;
        startRebase();
        cross(ext, inner);
        cross(inner, ext);
        interruptedInput();
        switches();
        releaseAll();
        endRebase();
        CFRelease(mouse);
        CFRelease(hid);
        puts("PASS concurrent pad routing, cursor handoff, independent clicks, wheel inertia, anonymous "
             "drag, device toggles");
    }
    return 0;
}
