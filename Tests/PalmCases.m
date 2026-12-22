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
static Touch testContacts[16];
static CGEventRef scroll, button;
static double ts;
static int packets, insidePassed, coasting;
static void sendFrame(int n) { frame(pad, testContacts, n, 0, 0); }
static BOOL sendWheel(int phase, int inertia, uint64_t device) {
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventMomentumPhase, inertia);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1, 15);
    CGEventSetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis2, -3);
    ts += .009;
    packets++;
    return route(kCGEventScrollWheel, scroll, device, ts, readContacts()) != NULL;
}
static void checkPair(int num) {
    for (int i = 0; i < num; i++) {
        assert(sendWheel(i ? 2 : 1, 0, target));
        assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1) == 15);
        assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis2) == -3);
        insidePassed++;
    }
}
static Touch finger(int id, float x, float y) { return (Touch){.state = 4, .ident = id, .x = x, .y = y}; }
static CGEventRef click(CGEventType kind) {
    CGEventSetType(button, kind);
    CGEventSetLocation(button, pointer);
    return route(kind, button, target, now(), readContacts());
}
static void reset(void) {
    sendFrame(0);
    current = (Contacts){0};
    clearWheel();
    disarmDrag();
    clearPin();
    finishQuiet();
    memset(held, 0, sizeof held);
    memset(dropped, 0, sizeof dropped);
    ts = now();
}
int main() {
    @autoreleasepool {
        target = 501;
        pad = (void *)0x777;
        includeMotion = filtering = YES;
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
                assert(interior(readContacts()) == 2 && displayArea(readContacts()) == 5);
                checkPair(middle[i]);
                sendFrame(1);
                assert(sendWheel(2, 0, target));
                assert(sendWheel(4, 0, target));
                coasting += 2;
                for (int k = 2; k < tails[i]; k++) {
                    assert(sendWheel(0, k == 2 ? 1 : 2, target));
                    coasting++;
                }
                if (i == 0 || i == 1) {
                    sendFrame(2);
                    assert(sendWheel(0, 3, target));
                    coasting++;
                } else
                    assert(sendWheel(0, 3, target));
            }
            testContacts[0] = finger(4, .43, .36);
            testContacts[1] = finger(5, .59, .46);
            testContacts[2] = finger(3, side ? .989 : .011, .04);
            sendFrame(2);
            checkPair(32);
            sendFrame(3);
            for (int i = 0; i < 64; i++) {
                assert(sendWheel(2, 0, target));
                insidePassed++;
            }
            sendFrame(2);
            assert(sendWheel(2, 0, target));
            sendFrame(1);
            assert(sendWheel(2, 0, target));
            assert(sendWheel(4, 0, target));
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
            assert(!sendWheel(1, 0, target));
            for (int i = 0; i < 70; i++)
                assert(!sendWheel(2, 0, target));
            sendFrame(0);
            assert(!sendWheel(4, 0, target));
            for (int i = 0; i < 85; i++)
                assert(!sendWheel(0, i ? 2 : 1, target));
            assert(!sendWheel(0, 3, target));
            assert(!wheel.valid);
            sendFrame(2);
            assert(sendWheel(1, 0, target + 17));
            assert(sendWheel(2, 0, 0));
            assert(!wheel.valid);
            includeMotion = NO;
            assert(sendWheel(1, 0, target));
            includeMotion = YES;
            testContacts[0].x = .44;
            sendFrame(2);
            assert(!sendWheel(1, 0, target));
            assert(!sendWheel(2, 0, target));
            testContacts[1].x = .53;
            sendFrame(2);
            assert(sendWheel(2, 0, target));
            assert(CGEventGetIntegerValueField(scroll, kCGScrollWheelEventScrollPhase) == 1);
            testContacts[1].x = edge;
            sendFrame(2);
            assert(!sendWheel(2, 0, target));
            assert(sendWheel(4, 0, target));
            assert(!CGEventGetIntegerValueField(scroll, kCGScrollWheelEventPointDeltaAxis1));
            assert(!sendWheel(0, 1, target));
            // Two palms and two fingers, including a fourth contact entering/leaving.
            reset();
            testContacts[0] = finger(1, .03, .04);
            testContacts[1] = finger(2, .96, .03);
            testContacts[2] = finger(3, .38, .67);
            testContacts[3] = finger(4, .55, .71);
            sendFrame(4);
            checkPair(12);
            assert(displayArea(readContacts()) == 5);
            sendFrame(2);
            assert(sendWheel(4, 0, target));
            assert(sendWheel(0, 1, target));
            assert(!sendWheel(1, 0, target));
            assert(!sendWheel(2, 0, target));
            // A real three-finger drag must ignore an unrelated outside palm, and
            // pause as soon as one of its original fingers leaves, even with a fourth center.
            reset();
            testContacts[0] = finger(61, .27, .53);
            testContacts[1] = finger(12, .43, .55);
            testContacts[2] = finger(23, .68, .52);
            testContacts[3] = finger(18, edge, .09);
            sendFrame(4);
            assert(click(kCGEventLeftMouseDown));
            assert(edgeDrag.memberCount == 3);
            assert(click(kCGEventLeftMouseDragged));
            assert(displayArea(readContacts()) == 6);
            testContacts[0].x = edge;
            sendFrame(4);
            assert(!click(kCGEventLeftMouseDragged));
            assert(displayArea(readContacts()) == 4);
            assert(!sendWheel(1, 0, target));
            testContacts[3].x = .51;
            sendFrame(4);
            assert(!click(kCGEventLeftMouseDragged));
            testContacts[0].x = .27;
            sendFrame(4);
            assert(click(kCGEventLeftMouseDragged));
            assert(click(kCGEventLeftMouseUp));
            assert(!held[0]);
            reset();
            testContacts[0] = finger(1, edge, .01);
            testContacts[1] = finger(2, .6, .43);
            sendFrame(1);
            assert(!click(kCGEventLeftMouseDown));
            assert(!click(kCGEventLeftMouseUp));
            current.entered[0] -= .20;
            sendFrame(2);
            assert(displayArea(readContacts()) == 3);
            assert(click(kCGEventMouseMoved));
            assert(click(kCGEventLeftMouseDown));
            assert(click(kCGEventLeftMouseUp));
            sendFrame(1);
            assert(readContacts().centerTapThrough > now());
            assert(click(kCGEventLeftMouseDown));
            assert(click(kCGEventLeftMouseUp));
            testContacts[0].ident = 8;
            sendFrame(1);
            assert(!click(kCGEventLeftMouseDown));
            assert(!click(kCGEventLeftMouseUp));
        }
        printf("PASS %d checks on wheel packets. Edge-only scroll including inertia blocked. Simultaneous "
               "palms, center taps, drag identity, mixed crossings and other-device inputs OK.\n",
               packets);
        CFRelease(scroll);
        CFRelease(button);
        CFRelease(hid);
        pad = NULL;
        endRebase();
    }
}
