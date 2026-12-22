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
int main() {
    @autoreleasepool {
        target = 101;
        includeMotion = filtering = YES;
        startRebase();
        assert(localSource);
        CGRect bounds = CGDisplayBounds(CGMainDisplayID());
        CGPoint live = CGPointMake(round(CGRectGetMidX(bounds)), round(CGRectGetMidY(bounds)));
        unsigned cases = 0;
        pad = (void *)0x1234;
        Touch tri[3] = {{.state = 4, .ident = 11, .x = .36, .y = .25},
                        {.state = 4, .ident = 12, .x = .50, .y = .54},
                        {.state = 4, .ident = 13, .x = .64, .y = .74}};
        CGEventSourceRef hid = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        CGEventRef u = CGEventCreateMouseEvent(hid, kCGEventLeftMouseDown, live, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(u, kCGEventSourceUnixProcessID, 0);
        CGEventSetIntegerValueField(u, kCGMouseEventSubtype, 3);
        assert(nativeDragEvent(u) && CGEventGetIntegerValueField(u, kCGMouseEventSubtype) == 3);
        unsigned cycles = 0;
        for (int start = 0; start < 2; start++)
            for (int side = 0; side < 2; side++)
                for (int j = 0; j < 3; j++) {
                    frame(pad, NULL, 0, 0, 0);
                    clearPin();
                    finishQuiet();
                    disarmDrag();
                    pointer = live;
                    warps = 0;
                    fakeHeld = NO;
                    for (int i = 0; i < 3; i++)
                        tri[i].x = .30 + .20 * i;
                    if (start)
                        tri[j].x = side ? .94 : .05;
                    frame(pad, tri, 3, 0, 0);
                    Contacts c = readContacts();
                    CGEventSetType(u, kCGEventLeftMouseDown);
                    CGEventSetLocation(u, live);
                    assert((route(kCGEventLeftMouseDown, u, target, now(), c) == NULL) == start);
                    int downs = start ? 0 : 1;
                    fakeHeld = !start;
                    assert(edgeDrag.active);
                    int pattern[] = {start, 1, 2, 3, 2, 1, 0, 0, 1, 0, 1, 0, 1};
                    for (int step = 0; step < sizeof pattern / sizeof pattern[0]; step++) {
                        int outside = pattern[step];
                        for (int i = 0; i < 3; i++) {
                            int idx = (i + j) % 3;
                            tri[idx].x =
                                i < outside ? (side ? .97 - .06 * i : .03 + .06 * i) : (.31 + .19 * idx);
                        }
                        for (int k = 0; k < 20; k++) {
                            for (int i = 0; i < 3; i++)
                                tri[i].y = .24 + .23 * i + .04 * sin(k * .2);
                            frame(pad, tri, 3, 0, 0);
                            c = readContacts();
                            assert(c.edge == outside);
                            CGEventSetType(u, kCGEventLeftMouseDragged);
                            CGEventSetLocation(u, CGPointMake(live.x + 5, live.y - 9));
                            CGEventRef out =
                                route(kCGEventLeftMouseDragged, u, (k % 5 == 4) ? target : 0, now(), c);
                            if (outside) {
                                assert(!out && lockedInterval && !gap(pointer, live));
                            } else {
                                assert(out == u && !lockedInterval);
                                if (CGEventGetType(out) == kCGEventLeftMouseDown) {
                                    assert(!downs && start);
                                    downs++;
                                    fakeHeld = YES;
                                } else
                                    assert(CGEventGetType(out) == kCGEventLeftMouseDragged);
                                if (!k && step && pattern[step - 1])
                                    assert(!gap(CGEventGetLocation(out), live));
                            }
                            assert(downs <= 1);
                            cases++;
                        }
                    }
                    assert(downs == 1 && fakeHeld);
                    double last = edgeDrag.last;
                    for (int remaining = 2; remaining >= 0; --remaining) {
                        frame(pad, tri, remaining, 0, 0);
                        CGEventSetType(u, kCGEventLeftMouseDragged);
                        assert(!route(kCGEventLeftMouseDragged, u, 0, last + .017 * (3 - remaining),
                                      readContacts()));
                    }
                    finishEdge(pin.epoch);
                    assert(!lockedInterval);
                    CGEventSetType(u, kCGEventLeftMouseUp);
                    assert(route(kCGEventLeftMouseUp, u, target, now() + .68, readContacts()) == u);
                    assert(!edgeDrag.active && !held[0] && !dropped[0]);
                    fakeHeld = NO;
                    cycles++;
                }
        frame(pad, NULL, 0, 0, 0);
        for (int i = 0; i < 3; i++)
            tri[i].x = .04 + .05 * i;
        frame(pad, tri, 3, 0, 0);
        Contacts c = readContacts();
        CGEventSetType(u, kCGEventLeftMouseDown);
        assert(!route(kCGEventLeftMouseDown, u, target, now(), c));
        CGEventSetType(u, kCGEventLeftMouseDragged);
        assert(route(kCGEventLeftMouseDragged, u, target + 1, now(), c) == u);
        CGEventSetIntegerValueField(u, kCGEventSourceUnixProcessID, getpid());
        assert(route(kCGEventLeftMouseDragged, u, 0, now(), c) == u);
        CGEventSetIntegerValueField(u, kCGEventSourceUnixProcessID, 0);
        CGEventSetIntegerValueField(u, kCGMouseEventSubtype, 0);
        assert(route(kCGEventLeftMouseDragged, u, 0, now(), c) == u);
        CGEventSetIntegerValueField(u, kCGMouseEventSubtype, 3);
        assert(!route(kCGEventLeftMouseDragged, u, 0, now(), c));
        CGEventSetType(u, kCGEventLeftMouseUp);
        assert(!route(kCGEventLeftMouseUp, u, target, now(), c));
        assert(!edgeDrag.active && !held[0] && !dropped[0]);
        CFRelease(hid);
        CFRelease(u);
        pad = NULL;
        endRebase();
        printf("PASS %u drag samples, %u repeated crossings, delayed starts=%lld pauses=%lld resumes=%lld; "
               "foreign mouse and app events preserved. No system input posted.\n",
               cases, cycles, dragStarted, dragPaused, dragResumed);
    }
}
