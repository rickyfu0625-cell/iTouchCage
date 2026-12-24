// Verify each strip independently, including the orientation of the vertical
// axis. Mouse actions are simulated only in memory.
#import <Cocoa/Cocoa.h>
#import <assert.h>
static CGPoint pointer;
static BOOL pressed;
static CGEventRef pointerEvent(CGEventSourceRef source) {
    CGEventRef e = CGEventCreate(source);
    CGEventSetLocation(e, pointer);
    return e;
}
static CGError freeze(CGPoint p) {
    pointer = p;
    return kCGErrorSuccess;
}
static bool mockButton(CGEventSourceStateID state, CGMouseButton b) { return b == 0 && pressed; }
#define CGEventCreate pointerEvent
#define CGWarpMouseCursorPosition freeze
#define CGEventSourceButtonState mockButton
#define main appMain
#include "Guard.m"
#undef main
static PadState *const fixturePad = &pads[ExternalPad];

typedef enum { Left, Right, Top, Bottom } Side;
static CGPoint edgePoint(Side side, double inwardDistance, double along) {
    switch (side) {
    case Left:
        return CGPointMake(inwardDistance, along);
    case Right:
        return CGPointMake(1 - inwardDistance, along);
    case Top:
        return CGPointMake(along, 1 - inwardDistance);
    case Bottom:
        return CGPointMake(along, inwardDistance);
    }
    abort();
}
static Touch point(int id, CGPoint p) { return (Touch){.ident = id, .state = 4, .x = p.x, .y = p.y}; }
static void configure(Side side, int percent) {
    double v[4] = {0};
    v[side] = percent / 100.;
    fixturePad->margin = marginsFromControls(v[0], v[1], v[2], v[3]);
}
static void resetSession(void) {
    fixturePad->contacts = (Contacts){0};
    disarmDrag(fixturePad);
    clearPin();
    finishQuiet();
    clearWheel(fixturePad);
    motionSource = (MotionSource){0};
    recent = (EdgePin){0};
    pressed = NO;
    memset(fixturePad->held, 0, sizeof fixturePad->held);
    memset(fixturePad->dropped, 0, sizeof fixturePad->dropped);
}
static void sample(Touch *a, int n) { frame(fixturePad->device, a, n, 0, 0); }
static BOOL sendMouse(CGEventRef event, CGEventType kind, uint64_t device) {
    CGEventSetType(event, kind);
    CGEventSetLocation(event, pointer);
    return route(fixturePad, kind, event, device, now(), readContacts(fixturePad)) != NULL;
}
static BOOL sendScroll(CGEventRef event, int phase, int inertia) {
    CGEventSetIntegerValueField(event, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventMomentumPhase, inertia);
    return route(fixturePad, kCGEventScrollWheel, event, fixturePad->target, now(),
                 readContacts(fixturePad)) != NULL;
}
int main(void) {
    @autoreleasepool {
        fixturePad->margin = marginsFromControls(.20, .20, 0, 0);
        fixturePad->device = (void *)0x174;
        fixturePad->target = 453;
        filtering = fixturePad->motion = YES;
        startRebase();
        assert(localSource);
        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        pointer = CGPointMake(round(CGRectGetMidX(bounds)), round(CGRectGetMidY(bounds)));
        CGEventSourceRef hid = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        CGEventRef button = CGEventCreateMouseEvent(hid, kCGEventLeftMouseDown, pointer, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(button, kCGEventSourceUnixProcessID, 0);
        CGEventSetIntegerValueField(button, kCGMouseEventSubtype, 3);
        CGEventRef wheelEvent = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, 12, -4);
        unsigned strips = 0, drags = 0, grids = 0;
        for (Side side = Left; side <= Bottom; side++) {
            for (int i = 0; i <= 40; i++) {
                resetSession();
                configure(side, i);
                // The exact inner boundary and all other strips remain usable.
                Touch exact = point(10, edgePoint(side, i / 100., .5));
                sample(&exact, 1);
                assert(readContacts(fixturePad).edge == 0);
                for (Side other = Left; other <= Bottom; other++) {
                    Touch isolated = point(10, edgePoint(other, 0, .5));
                    sample(&isolated, 1);
                    assert(readContacts(fixturePad).edge == (other == side && i > 0));
                }
                if (i == 0)
                    continue;
                resetSession();
                Touch touch[4] = {point(11, edgePoint(side, (i - .1) / 100., .45)),
                                  point(12, edgePoint(side, i / 200., .60)), point(13, CGPointMake(.49, .48)),
                                  point(14, CGPointMake(.54, .52))};
                sample(touch, 1);
                assert(!sendMouse(button, kCGEventMouseMoved, fixturePad->target));
                assert(sendMouse(button, kCGEventMouseMoved, fixturePad->target + 1));
                assert(!sendMouse(button, kCGEventLeftMouseDown, fixturePad->target));
                assert(!sendMouse(button, kCGEventLeftMouseUp, fixturePad->target));
                sample(NULL, 0);
                assert(!sendMouse(button, kCGEventLeftMouseDown, fixturePad->target)); // delayed tap
                assert(!sendMouse(button, kCGEventLeftMouseUp, fixturePad->target));
                sample(touch, 2);
                assert(!sendScroll(wheelEvent, kCGScrollPhaseBegan, 0));
                assert(!sendScroll(wheelEvent, kCGScrollPhaseChanged, 0));
                assert(!sendScroll(wheelEvent, kCGScrollPhaseEnded, 0));
                assert(!sendScroll(wheelEvent, 0, kCGMomentumScrollPhaseBegin));
                assert(!sendScroll(wheelEvent, 0, kCGMomentumScrollPhaseEnd));
                sample(touch + 1, 3); // outside palm plus two central fingers
                assert(displayArea(fixturePad, readContacts(fixturePad)) == 5);
                assert(sendScroll(wheelEvent, kCGScrollPhaseBegan, 0));
                assert(sendScroll(wheelEvent, kCGScrollPhaseChanged, 0));
                sample(touch + 1, 1);
                assert(sendScroll(wheelEvent, kCGScrollPhaseEnded, 0));
                assert(sendScroll(wheelEvent, 0, kCGMomentumScrollPhaseBegin));
                assert(sendScroll(wheelEvent, 0, kCGMomentumScrollPhaseEnd));
                sample(touch + 2, 1);
                assert(sendMouse(button, kCGEventMouseMoved, fixturePad->target));
                assert(sendMouse(button, kCGEventLeftMouseDown, fixturePad->target));
                assert(sendMouse(button, kCGEventLeftMouseUp, fixturePad->target));
                strips++;
                for (int startOutside = 0; startOutside < 2; startOutside++)
                    for (int first = 0; first < 3; first++) {
                        resetSession();
                        Touch trio[3] = {point(1, CGPointMake(.43, .45)), point(2, CGPointMake(.51, .52)),
                                         point(3, CGPointMake(.56, .57))};
                        Touch inside = trio[first],
                              outside = point(inside.ident, edgePoint(side, i / 200., .5));
                        if (startOutside)
                            trio[first] = outside;
                        sample(trio, 3);
                        int downs = sendMouse(button, kCGEventLeftMouseDown, fixturePad->target);
                        pressed = downs;
                        assert(downs == !startOutside);
                        for (int pass = 0; pass < 3; pass++) {
                            trio[first] = outside;
                            sample(trio, 3);
                            assert(!sendMouse(button, kCGEventLeftMouseDragged, 0));
                            assert(displayArea(fixturePad, readContacts(fixturePad)) == 4);
                            assert(!sendMouse(button, kCGEventLeftMouseDragged, fixturePad->target));
                            trio[first] = inside;
                            sample(trio, 3);
                            assert(sendMouse(button, kCGEventLeftMouseDragged, 0));
                            if (CGEventGetType(button) == kCGEventLeftMouseDown)
                                downs++;
                            assert(downs == 1);
                            pressed = YES;
                            assert(sendMouse(button, kCGEventLeftMouseDragged, 0));
                            assert(CGEventGetType(button) == kCGEventLeftMouseDragged);
                        }
                        sample(NULL, 0);
                        assert(sendMouse(button, kCGEventLeftMouseUp, fixturePad->target));
                        assert(!fixturePad->held[0] && !fixturePad->dropped[0] && !fixturePad->drag.active);
                        drags++;
                    }
            }
        }
        resetSession();
        fixturePad->margin = marginsFromControls(.11, .19, .12, .24);
        for (int x = 0; x <= 100; x++)
            for (int y = 0; y <= 100; y++) {
                Touch t = point(1, CGPointMake(x / 100., y / 100.));
                sample(&t, 1);
                BOOL outside = (x < 11 || x > 81 || y < 24 || y > 88);
                assert(readContacts(fixturePad).edge == outside);
                grids++;
            }
        CFRelease(wheelEvent);
        CFRelease(button);
        CFRelease(hid);
        endRebase();
        fixturePad->device = NULL;
        printf("PASS all four edges, 0–40%%, %u active widths, %u three-finger gestures, %u asymmetric grid "
               "points including corners\n",
               strips, drags, grids);
        return 0;
    }
}
