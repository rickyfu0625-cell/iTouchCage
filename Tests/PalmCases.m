#import <Cocoa/Cocoa.h>
#import <assert.h>
static CGPoint pointer;
static unsigned warps;
static CGEventRef mockCreate(CGEventSourceRef s) {
    CGEventRef q = CGEventCreate(s);
    CGEventSetLocation(q, pointer);
    return q;
}
static CGError mockWarp(CGPoint a) {
    pointer = a;
    warps++;
    return kCGErrorSuccess;
}
static bool mockPress(CGEventSourceStateID s, CGMouseButton b) { return false; }
#define CGEventCreate mockCreate
#define CGWarpMouseCursorPosition mockWarp
#define CGEventSourceButtonState mockPress
#define main guardMain
#include "Guard.m"
#undef main
static PadState *const fixturePad = &pads[ExternalPad];
static Touch testContacts[16];
static CGEventRef scroll, button;
static double ts;
static int packets, insidePassed, coasting;
static void sendFrame(int n) { frame(fixturePad->device, testContacts, n, 0, 0); }
static BOOL sendWheel(int phase, int inertia, uint64_t device) {
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventMomentumPhase, inertia);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1, 15);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis2, -3);
    ts += .009;
    packets++;
    return route(fixturePad, kCGEventScrollWheel, scroll, device, ts, readContacts(fixturePad)) != NULL;
}
static void checkPair(int num) {
    for (int i = 0; i < num; i++) {
        assert(sendWheel(i ? 2 : 1, 0, fixturePad->target));
        assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1) == 15);
        assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis2) == -3);
        insidePassed++;
    }
}
static Touch finger(int id, float x, float y) { return (Touch){.state = 4, .ident = id, .x = x, .y = y}; }
static CGEventRef click(CGEventType kind) {
    CGEventSetType(button, kind);
    CGEventSetLocation(button, pointer);
    return route(fixturePad, kind, button, fixturePad->target, now(), readContacts(fixturePad));
}
static void reset(void) {
    sendFrame(0);
    fixturePad->contacts = (Contacts){0};
    clearWheel(fixturePad);
    disarmDrag(fixturePad);
    clearPin();
    finishQuiet();
    memset(fixturePad->held, 0, sizeof fixturePad->held);
    memset(fixturePad->dropped, 0, sizeof fixturePad->dropped);
    ts = now();
}
int main() {
    @autoreleasepool {
        fixturePad->margin = marginsFromControls(.20, .20, 0, 0);
        fixturePad->target = 501;
        fixturePad->device = (void *)0x777;
        fixturePad->motion = filtering = YES;
        startRebase();
        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        pointer = CGPointMake(round(CGRectGetMidX(bounds)), round(CGRectGetMidY(bounds)));
        scroll = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, 15, -3);
        CGEventSourceRef hid = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        button = CGEventCreateMouseEvent(hid, kCGEventLeftMouseDown, pointer, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(button, kCGEventSourceUnixProcessID, 0);
        CGEventSetIntegerValueField(button, kCGMouseEventSubtype, 3);
        assert(nativeDragEvent(button));
        // Generated short and long scroll sequences, with and without momentum.
        int middle[] = {4, 8, 16, 32, 64}, tails[] = {4, 6, 8, 10, 12};
        for (int side = 0; side < 2; side++) {
            reset();
            testContacts[0] = finger(3, side ? .989 : .011, .04);
            testContacts[1] = finger(4, .43, .36);
            testContacts[2] = finger(5, .59, .46);
            sendFrame(1);
            for (int i = 0; i < 5; i++) {
                sendFrame(3);
                assert(interior(readContacts(fixturePad)) == 2 &&
                       displayArea(fixturePad, readContacts(fixturePad)) == 5);
                checkPair(middle[i]);
                sendFrame(1);
                assert(sendWheel(2, 0, fixturePad->target));
                assert(sendWheel(4, 0, fixturePad->target));
                coasting += 2;
                for (int k = 2; k < tails[i]; k++) {
                    assert(sendWheel(0, k == 2 ? 1 : 2, fixturePad->target));
                    coasting++;
                }
                if (i == 0 || i == 1) {
                    sendFrame(2);
                    assert(sendWheel(0, 3, fixturePad->target));
                    coasting++;
                } else
                    assert(sendWheel(0, 3, fixturePad->target));
            }
            testContacts[0] = finger(4, .43, .36);
            testContacts[1] = finger(5, .59, .46);
            testContacts[2] = finger(3, side ? .989 : .011, .04);
            sendFrame(2);
            checkPair(32);
            sendFrame(3);
            for (int i = 0; i < 64; i++) {
                assert(sendWheel(2, 0, fixturePad->target));
                insidePassed++;
            }
            sendFrame(2);
            assert(sendWheel(2, 0, fixturePad->target));
            sendFrame(1);
            assert(sendWheel(2, 0, fixturePad->target));
            assert(sendWheel(4, 0, fixturePad->target));
            assert(mixedScroll == 188 * (side + 1));
        }
        printf("PASS mixed center scrolling, %d release and inertia checks, regular two-finger scrolling. No "
               "posted input.\n",
               coasting);
        for (int side = 0; side < 2; side++) {
            reset();
            float edge = side ? .955 : .046;
            testContacts[0] = finger(20, edge, .05);
            testContacts[1] = finger(21, edge, .42);
            sendFrame(2);
            assert(!sendWheel(1, 0, fixturePad->target));
            for (int i = 0; i < 70; i++)
                assert(!sendWheel(2, 0, fixturePad->target));
            sendFrame(0);
            assert(!sendWheel(4, 0, fixturePad->target));
            for (int i = 0; i < 85; i++)
                assert(!sendWheel(0, i ? 2 : 1, fixturePad->target));
            assert(!sendWheel(0, 3, fixturePad->target));
            assert(!fixturePad->wheel.valid);
            sendFrame(2);
            assert(sendWheel(1, 0, fixturePad->target + 17));
            assert(sendWheel(2, 0, 0));
            assert(!fixturePad->wheel.valid);
            fixturePad->motion = NO;
            assert(sendWheel(1, 0, fixturePad->target));
            fixturePad->motion = YES;
            testContacts[0].x = .44;
            sendFrame(2);
            assert(!sendWheel(1, 0, fixturePad->target));
            assert(!sendWheel(2, 0, fixturePad->target));
            testContacts[1].x = .53;
            sendFrame(2);
            assert(sendWheel(2, 0, fixturePad->target));
            assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventScrollPhase) == 1);
            testContacts[1].x = edge;
            sendFrame(2);
            assert(!sendWheel(2, 0, fixturePad->target));
            assert(sendWheel(4, 0, fixturePad->target));
            assert(!CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1));
            assert(!sendWheel(0, 1, fixturePad->target));
            // Two palms and two fingers, including a fourth contact entering/leaving.
            reset();
            testContacts[0] = finger(1, .03, .04);
            testContacts[1] = finger(2, .96, .03);
            testContacts[2] = finger(3, .38, .67);
            testContacts[3] = finger(4, .55, .71);
            sendFrame(4);
            checkPair(12);
            assert(displayArea(fixturePad, readContacts(fixturePad)) == 5);
            sendFrame(2);
            assert(sendWheel(4, 0, fixturePad->target));
            assert(sendWheel(0, 1, fixturePad->target));
            assert(!sendWheel(1, 0, fixturePad->target));
            assert(!sendWheel(2, 0, fixturePad->target));
            // A real three-finger drag must ignore an unrelated outside palm, and
            // pause as soon as one of its original fingers leaves, even with a fourth center.
            reset();
            testContacts[0] = finger(61, .27, .53);
            testContacts[1] = finger(12, .43, .55);
            testContacts[2] = finger(23, .68, .52);
            testContacts[3] = finger(18, edge, .09);
            sendFrame(4);
            assert(click(kCGEventLeftMouseDown));
            assert(fixturePad->drag.memberCount == 3);
            assert(click(kCGEventLeftMouseDragged));
            assert(displayArea(fixturePad, readContacts(fixturePad)) == 6);
            testContacts[0].x = edge;
            sendFrame(4);
            assert(!click(kCGEventLeftMouseDragged));
            assert(displayArea(fixturePad, readContacts(fixturePad)) == 4);
            assert(!sendWheel(1, 0, fixturePad->target));
            testContacts[3].x = .51;
            sendFrame(4);
            assert(!click(kCGEventLeftMouseDragged));
            testContacts[0].x = .27;
            sendFrame(4);
            assert(click(kCGEventLeftMouseDragged));
            assert(click(kCGEventLeftMouseUp));
            assert(!fixturePad->held[0]);
            reset();
            testContacts[0] = finger(1, edge, .01);
            testContacts[1] = finger(2, .6, .43);
            sendFrame(1);
            assert(!click(kCGEventLeftMouseDown));
            assert(!click(kCGEventLeftMouseUp));
            fixturePad->contacts.entered[0] -= .20;
            sendFrame(2);
            assert(displayArea(fixturePad, readContacts(fixturePad)) == 3);
            assert(click(kCGEventMouseMoved));
            assert(click(kCGEventLeftMouseDown));
            assert(click(kCGEventLeftMouseUp));
            sendFrame(1);
            assert(readContacts(fixturePad).centerTapThrough > now());
            assert(click(kCGEventLeftMouseDown));
            assert(click(kCGEventLeftMouseUp));
            testContacts[0].ident = 8;
            sendFrame(1);
            assert(!click(kCGEventLeftMouseDown));
            assert(!click(kCGEventLeftMouseUp));
        }
        // Start inertia normally, then take over with a new edge control.
        // Only a client that received momentum should see a zero-delta end.
        for (int started = 0; started <= 1; started++) {
            reset();
            testContacts[0] = finger(31, .4, .3);
            testContacts[1] = finger(32, .5, .5);
            sendFrame(2);
            assert(sendWheel(kCGScrollPhaseBegan, 0, fixturePad->target));
            assert(sendWheel(kCGScrollPhaseEnded, 0, fixturePad->target));
            fixturePad->contacts.controlScroll = !started;
            assert(sendWheel(0, kCGMomentumScrollPhaseBegin, fixturePad->target) == started);
            fixturePad->contacts.controlScroll = YES;
            assert(!sendWheel(0, kCGMomentumScrollPhaseContinue, fixturePad->target));
            fixturePad->contacts.controlScroll = NO;
            assert(!sendWheel(0, kCGMomentumScrollPhaseContinue, fixturePad->target));
            assert(sendWheel(0, kCGMomentumScrollPhaseEnd, fixturePad->target) == started);
            if (started)
                assert(!CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1));
            assert(!fixturePad->wheel.valid);
        }
        printf("PASS %d checks on wheel packets. Edge-only scroll including inertia blocked. Simultaneous "
               "palms, center taps, drag identity, mixed crossings and other-device inputs OK.\n",
               packets);
        CFRelease(scroll);
        CFRelease(button);
        CFRelease(hid);
        fixturePad->device = NULL;
        endRebase();
    }
}
