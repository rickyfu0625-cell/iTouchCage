#import <Cocoa/Cocoa.h>
static CGError forbidWarp(CGPoint pt) { abort(); }
#define CGWarpMouseCursorPosition forbidWarp
#define main appMain
#include "Guard.m"
#undef main
static PadState *const fixturePad = &pads[ExternalPad];
int main(void) {
    @autoreleasepool {
        fixturePad->margin = marginsFromControls(.20, .20, 0, 0);
        fixturePad->device = (void *)0x1234;
        fixturePad->target = 101;
        assert(inBand(CGPointMake(.199, .5), fixturePad->margin) &&
               inBand(CGPointMake(.801, .5), fixturePad->margin));
        assert(!inBand(CGPointMake(.201, .5), fixturePad->margin) &&
               !inBand(CGPointMake(.799, .5), fixturePad->margin));
        assert(!inBand(CGPointMake(.5, .001), fixturePad->margin) &&
               !inBand(CGPointMake(.5, .999), fixturePad->margin));
        Touch t[2] = {{.ident = 1, .state = 4, .x = .1, .y = .5}, {.ident = 2, .state = 4, .x = .6, .y = .7}};
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).until > now());
        assert(!shouldDrop(fixturePad, kCGEventMouseMoved, fixturePad->target + 1, YES));
        assert(!shouldDrop(fixturePad, kCGEventMouseMoved, fixturePad->target, YES));
        assert(!shouldDrop(fixturePad, kCGEventScrollWheel, fixturePad->target, YES));
        fixturePad->motion = YES;
        assert(shouldDrop(fixturePad, kCGEventMouseMoved, fixturePad->target, YES));
        assert(shouldDrop(fixturePad, kCGEventScrollWheel, fixturePad->target, YES));
        fixturePad->motion = NO;
        assert(shouldDrop(fixturePad, kCGEventLeftMouseDown, fixturePad->target, YES));
        assert(shouldDrop(fixturePad, kCGEventLeftMouseDragged, fixturePad->target, NO));
        assert(!shouldDrop(fixturePad, kCGEventLeftMouseUp, fixturePad->target + 1, YES));
        assert(shouldDrop(fixturePad, kCGEventLeftMouseUp, fixturePad->target, NO));
        assert(!shouldDrop(fixturePad, kCGEventRightMouseDown, fixturePad->target, NO));
        assert(!shouldDrop(fixturePad, kCGEventRightMouseDragged, fixturePad->target, YES));
        assert(!shouldDrop(fixturePad, kCGEventRightMouseUp, fixturePad->target, YES));
        frame(fixturePad->device, t, 2, 0, 0);
        assert(!readContacts(fixturePad).until);
        assert(blockFor(readContacts(fixturePad), kCGEventLeftMouseDown, now()));
        assert(!blockFor(readContacts(fixturePad), kCGEventMouseMoved, now()));
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).until > now());
        frame(fixturePad->device, NULL, 0, 0, 0);
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).until);
        frame(fixturePad->device, NULL, 0, 0, 0);
        assert(readContacts(fixturePad).until > now());
        [NSThread sleepForTimeInterval:.16];
        assert(readContacts(fixturePad).until < now());
        t[0].x = .93;
        t[0].y = .03;
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).until > now());
        t[0].x = .5;
        frame(fixturePad->device, t, 1, 0, 0);
        assert(!readContacts(fixturePad).until);
        assert(!shouldDrop(fixturePad, kCGEventLeftMouseDown, fixturePad->target, NO));
        t[0].x = .94;
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).until > now());
        assert(!shouldDrop(fixturePad, kCGEventLeftMouseDragged, fixturePad->target, YES));
        assert(!shouldDrop(fixturePad, kCGEventLeftMouseUp, fixturePad->target, YES));
        assert(shouldDrop(fixturePad, kCGEventLeftMouseDown, fixturePad->target,
                          blockFor(readContacts(fixturePad), kCGEventLeftMouseDown, now())));
        assert(shouldDrop(fixturePad, kCGEventLeftMouseUp, fixturePad->target, NO));
        frame(fixturePad->device, NULL, 0, 0, 0);
        assert(blockFor(readContacts(fixturePad), kCGEventLeftMouseDown, now()));
        frame(fixturePad->device, t + 1, 1, 0, 0);
        assert(!blockFor(readContacts(fixturePad), kCGEventLeftMouseDown, now()));
        frame(fixturePad->device, NULL, 17, 0, 0);
        assert(!blockFor(readContacts(fixturePad), kCGEventLeftMouseDown, now()));
        Margins m = {.1, .15, .18, .2};
        assert(inBand(CGPointMake(.05, .5), m) && inBand(CGPointMake(.9, .5), m));
        assert(inBand(CGPointMake(.5, .12), m) && inBand(CGPointMake(.5, .9), m));
        assert(!inBand(CGPointMake(.5, .5), m));
        CGPoint a = {150, 230}, b = {152, 227}, g, q;
        CGRect bounds = CGRectMake(-1800, -900, 1800, 900);
        for (int xx = 0; xx < 4; xx++)
            for (int yy = 0; yy < 4; yy++) {
                double x = (double[]){-1800, -1600.1, -1, -.01}[xx], y = (double[]){-900, -80, -1, -.001}[yy];
                assert(syncPoints(CGPointMake(x, y), bounds, &g, &q));
                assert(gap(g, q) == 1);
                assert(CGRectContainsPoint(bounds, g) && CGRectContainsPoint(bounds, q));
            }
        assert(!syncPoints(CGPointMake(0, 0), bounds, &g, &q));
        EdgePin prev = {9, a, CGPointMake(150, 395), now(), YES};
        assert(staleStep(prev, a, CGPointMake(150, 396), CGPointMake(0, 1), &g) && g.y == 231);
        assert(!staleStep(prev, a, CGPointMake(150, 231), CGPointMake(0, 1), &g));
        assert(!staleStep(prev, b, CGPointMake(150, 396), CGPointMake(0, 1), &g));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 1, 1));
        assert(!confirmedContinuation(fixturePad->target, fixturePad->target, YES, YES, YES, 1, 1.01));
        assert(confirmedContinuation(0, fixturePad->target, YES, YES, YES, 1, 1.02));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, NO, 1, 1.03));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 1, 1.035));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 2, 1.04));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 1, 1.2));
        assert(!confirmedContinuation(fixturePad->target, fixturePad->target, YES, YES, YES, 2, 1.3));
        assert(!confirmedContinuation(fixturePad->target + 1, fixturePad->target, YES, YES, YES, 2, 1.31));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 2, 1.32));
        assert(!confirmedContinuation(fixturePad->target, fixturePad->target, YES, YES, YES, 3, 1.4));
        assert(!confirmedContinuation(0, fixturePad->target, YES, NO, YES, 3, 1.41));
        assert(!confirmedContinuation(0, fixturePad->target, YES, YES, YES, 3, 1.42));
        t[0].x = .03;
        frame(fixturePad->device, t, 1, 0, 0);
        uint64_t f = readContacts(fixturePad).epoch;
        assert(f);
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).epoch == f);
        frame(fixturePad->device, NULL, 0, 0, 0);
        assert(readContacts(fixturePad).epoch == f);
        frame(fixturePad->device, t, 1, 0, 0);
        assert(readContacts(fixturePad).epoch != f);
        frame(fixturePad->device, t + 1, 1, 0, 0);
        assert(!readContacts(fixturePad).epoch);
        // Three fingers may straddle a boundary. Re-evaluate the group on
        // every frame, both into the center and out of it.
        Touch tri[3] = {{.state = 4, .ident = 9, .x = .04, .y = .55},
                        {.state = 4, .ident = 10, .x = .24, .y = .5},
                        {.state = 4, .ident = 11, .x = .37, .y = .42}};
        fixturePad->motion = YES;
        for (int direction = 0; direction < 2; direction++) {
            frame(fixturePad->device, NULL, 0, 0, 0);
            tri[0].x = direction ? .96 : .04;
            frame(fixturePad->device, tri, 3, 0, 0);
            Contacts edgeGroup = readContacts(fixturePad);
            assert(edgeGroup.count == 3 && edgeGroup.edge == 1 && edgeGroup.edgeTriple && edgeGroup.epoch);
            assert(blockFor(edgeGroup, kCGEventMouseMoved, now()) &&
                   blockFor(edgeGroup, kCGEventLeftMouseDown, now()));
            tri[0].x = .45;
            frame(fixturePad->device, tri, 3, 0, 0);
            assert(!readContacts(fixturePad).edgeTriple && !readContacts(fixturePad).edge &&
                   !readContacts(fixturePad).epoch);
            frame(fixturePad->device, NULL, 0, 0, 0);
            frame(fixturePad->device, tri, 3, 0, 0);
            assert(!readContacts(fixturePad).edgeTriple &&
                   !blockFor(readContacts(fixturePad), kCGEventMouseMoved, now()));
            assert(!shouldDrop(fixturePad, kCGEventLeftMouseDown, fixturePad->target, NO));
            tri[0].x = direction ? .95 : .05;
            frame(fixturePad->device, tri, 3, 0, 0);
            assert(readContacts(fixturePad).edgeTriple && readContacts(fixturePad).until > now());
            assert(!shouldDrop(fixturePad, kCGEventLeftMouseUp, fixturePad->target, YES));
            frame(fixturePad->device, tri, 2, 0, 0);
            assert(!readContacts(fixturePad).edgeTriple && !readContacts(fixturePad).until);
        }
        frame(fixturePad->device, NULL, 0, 0, 0);
        // A normal move to the previous raw endpoint is not a queued offset.
        assert(!staleStep(prev, a, CGPointMake(150, 396), CGPointMake(0, 166), &g));
        assert(staleStep(prev, a, CGPointMake(150, 395), CGPointZero, &g) && gap(g, a) == 0);
        assert(staleStep(prev, a, CGPointMake(148, 393), CGPointMake(-2, -2), &g) && g.x == 148 &&
               g.y == 228);
        assert(staleDelta(prev, a, CGPointMake(150, 231), CGPointMake(0, -163)));
        assert(!staleDelta(prev, a, CGPointMake(150, 231), CGPointMake(0, 1)));
        assert(!staleDelta(prev, a, CGPointMake(150, 231), CGPointMake(0, 150)));
        assert(!staleDelta(prev, b, CGPointMake(150, 231), CGPointMake(0, -163)));
        for (int x = -160; x <= 160; x += 8)
            for (int y = -160; y <= 160; y += 8) {
                if (!x && !y)
                    continue;
                CGPoint hidden = CGPointMake(a.x + x, a.y + y);
                EdgePin q1 = {99, a, hidden, now(), YES};
                for (int step = -4; step <= 4; step++) {
                    CGPoint delta = CGPointMake(step, -step), r;
                    CGPoint queued = CGPointMake(hidden.x + step, hidden.y - step);
                    CGPoint expected = CGPointMake(a.x + step, a.y - step);
                    assert(staleStep(q1, a, queued, delta, &r) && gap(r, expected) < .01);
                    assert(!staleStep(q1, a, expected, delta, &r));
                    assert(!staleStep(q1, a, queued, subtractPt(queued, a), &r));
                    assert(staleDelta(q1, a, expected, CGPointMake(-x + step, -y - step)));
                }
            }
        // Exercise the actual routing path. Events below stay in memory only.
        fixturePad->motion = YES;
        t[0].x = .965;
        t[0].y = .432;
        frame(fixturePad->device, t, 1, 0, 0);
        t[0].y = .47;
        frame(fixturePad->device, t, 1, 0, 0);
        Contacts edge = readContacts(fixturePad), center = {0};
        CGEventRef u = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, b, kCGMouseButtonLeft);
        assert(u);
        double sampleTime = edge.movingUntil - .020;
        CGEventSetIntegerValueField(u, kCGEventSourceUnixProcessID, 0);
        assert(route(fixturePad, kCGEventMouseMoved, u, fixturePad->target, sampleTime, edge) == NULL &&
               pin.pending);
        assert(route(fixturePad, kCGEventMouseMoved, u, 0, sampleTime + .002, edge) == NULL &&
               correlated == 1);
        assert(route(fixturePad, kCGEventMouseMoved, u, fixturePad->target + 1, now(), edge) == u &&
               !pin.pending);
        assert(gap(CGEventGetLocation(u), b) < .01);
        assert(route(fixturePad, kCGEventMouseMoved, u, 0, sampleTime + .002, edge) == u && correlated == 1);
        assert(route(fixturePad, kCGEventMouseMoved, u, fixturePad->target, now(), center) == u);
        assert(route(fixturePad, kCGEventLeftMouseDown, u, fixturePad->target, now(), edge) == NULL);
        assert(route(fixturePad, kCGEventLeftMouseDragged, u, fixturePad->target, now(), center) == NULL &&
               pin.pending);
        assert(route(fixturePad, kCGEventLeftMouseUp, u, fixturePad->target, now(), center) == NULL);
        clearPin();
        assert(route(fixturePad, kCGEventLeftMouseDown, u, fixturePad->target, now(), center) == u);
        assert(route(fixturePad, kCGEventLeftMouseDragged, u, fixturePad->target, now(), edge) == u);
        assert(route(fixturePad, kCGEventLeftMouseUp, u, fixturePad->target, now(), edge) == u);
        assert(route(fixturePad, kCGEventScrollWheel, u, fixturePad->target, now(), edge) == NULL);
        assert(route(fixturePad, kCGEventScrollWheel, u, fixturePad->target + 1, now(), edge) == u);
        assert(route(fixturePad, kCGEventLeftMouseDown, u, fixturePad->target + 1, now(), edge) == u);
        CFRelease(u);
        puts("PASS 15120 queued, freshly synchronized and normal steps, plus click/drag and other-device "
             "routing");
        puts("PASS synthetic filtering and gesture sequences");
        return 0;
    }
}
