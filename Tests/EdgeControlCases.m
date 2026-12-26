// Drive the real recognizer, worker and scroll routing. Never open actual
// hardware, install event taps or post synthetic events to the user's session.
#define main appMain
#include "Guard.m"
#undef main
#include "LevelWorkerFixture.h"
static PadState *const fixturePad = &pads[ExternalPad];
static void configureFixture(EdgeLayout layout, BOOL reset) {
    os_unfair_lock_lock(&lock);
    configureLevelsLocked(fixturePad, layout, reset);
    os_unfair_lock_unlock(&lock);
}

static const Margins strips = {.15, .15, .15, .15};
static const EdgeLayout all = {YES, {AdjustBrightness, AdjustVolume, AdjustVolume, AdjustBrightness}};
static CGPoint at(EdgeSide side, double u, double v) {
    switch (side) {
    case LeftSide:
        return CGPointMake(.05 + v, u);
    case RightSide:
        return CGPointMake(.95 + v, u);
    case TopSide:
        return CGPointMake(u, .95 + v);
    case BottomSide:
        return CGPointMake(u, .05 + v);
    default:
        return CGPointMake(.5, .5);
    }
}
static Contacts raw(double t, int num, CGPoint a, CGPoint b) {
    Contacts c = {.frameTime = t, .count = num, .p = {a, b, {.5, .5}}, .ids = {10, 23, 44}};
    for (int i = 0; i < num; i++)
        c.edge += inBand(c.p[i], strips);
    return c;
}
static int step(EdgeGesture *g, Contacts c) { return trackGesture(g, &c, strips, all); }
static void directions(void) {
    for (int i = 0; i < SideCount; i++) {
        for (int action = AdjustBrightness; action <= AdjustVolume; action++) {
            for (int sign = -1; sign <= 1; sign += 2) {
                EdgeLayout layout = all;
                layout.actions[i] = action;
                EdgeGesture g = {0};
                Contacts c = raw(1, 1, at(i, .4, 0), at(i, .56, .012));
                assert(!trackGesture(&g, &c, strips, layout) && g.phase == FirstDown);
                c.frameTime += .1;
                c.count = c.edge = 2;
                assert(!trackGesture(&g, &c, strips, layout) && g.phase == Armed);
                assert(g.action == action && g.side == i);
                double inc = .074 * sign;
                Contacts moved = raw(1.15, 2, at(i, .56 + inc, .012), at(i, .4 + inc, 0));
                moved.ids[0] = 23;
                moved.ids[1] = 10; // raw order can change
                assert(sign * trackGesture(&g, &moved, strips, layout) > 0 && g.claimed);
                c.frameTime = 1.21;
                assert(sign * trackGesture(&g, &c, strips, layout) < 0);
                c.count = c.edge = 1;
                assert(!trackGesture(&g, &c, strips, layout) && g.phase == WaitForLift);
                c.count = c.edge = 2;
                assert(!trackGesture(&g, &c, strips, layout) && g.phase == WaitForLift);
                c.count = c.edge = 0;
                assert(!trackGesture(&g, &c, strips, layout) && !g.claimed && g.phase == GestureIdle);
            }
        }
    }
    assert(sideAt(CGPointMake(.15, .15), strips) == SideCount);
    assert(sideAt(CGPointMake(.85, .85), strips) == SideCount);
    assert(sideAt(CGPointMake(.98, .98), strips) == RightSide);
    assert(sideAt(CGPointMake(.01, .02), strips) == LeftSide);
    for (int i = 0; i < presetCount; i++) {
        EdgeLayout l = presetLayout(presets[i]);
        assert(l.enabled && l.actions[presets[i].first] == presets[i].a &&
               l.actions[presets[i].second] == presets[i].b);
    }
    assert(presetLayout(presets[4]).actions[BottomSide] == AdjustVolume &&
           presetLayout(presets[4]).actions[TopSide] == AdjustVolume);
}
static void rejection(void) {
    CGPoint a = {.05, .4}, b = {.1, .55}, center = {.48, .52};
    Contacts pair = raw(1, 2, a, b);
    for (int i = 0; i < 15; i++) {
        EdgeGesture g = {0};
        Contacts first = pair, second = raw(1.1, 2, CGPointMake(.05, .5), CGPointMake(.1, .65));
        EdgeLayout config = all;
        Margins bounds = strips;
        switch (i) {
        case 0:
            first = raw(1, 2, center, center);
            break; // entering from center
        case 1:
            first = raw(1, 2, a, center);
            break;
        case 2:
            first = raw(1, 2, a, CGPointMake(.92, .55));
            break;
        case 3:
            first = raw(1, 3, a, b);
            break;
        case 4:
            first = raw(1, 1, a, b);
            second = pair;
            second.frameTime = 1.24;
            break;
        case 5:
            first.invalid = YES;
            break;
        case 6:
            second.ids[1] = 25;
            break;
        case 7:
            second = raw(1.1, 2, CGPointMake(.05, .53), b);
            break;
        case 8:
            second = raw(1.1, 2, CGPointMake(.05, .5), CGPointMake(.1, .45));
            break;
        case 9:
            config.enabled = NO;
            break;
        case 10:
            config.actions[LeftSide] = ProtectOnly;
            break;
        case 11:
            bounds.left = 0;
            break;
        case 12:
            second.frameTime = 1.8;
            break;
        case 13:
            second = raw(1.1, 2, CGPointMake(.13, .4), CGPointMake(.142, .55));
            break;
        case 14:
            first.ids[1] = first.ids[0];
            break;
        }
        assert(!trackGesture(&g, &first, bounds, config));
        assert(!trackGesture(&g, &second, bounds, config));
        assert(!g.claimed && g.phase == WaitForLift);
        pair.frameTime = second.frameTime + .02;
        assert(!step(&g, pair) && g.phase == WaitForLift);
        pair.frameTime = 1;
    }
    EdgeGesture g = {0};
    assert(!step(&g, pair));
    for (int i = 0; i < 100; i++) {
        double wiggle = (i % 2 ? .005 : -.005);
        assert(
            !step(&g, raw(1.01 + i * .01, 2, CGPointMake(.05, .4 + wiggle), CGPointMake(.10, .55 + wiggle))));
    }
    assert(g.phase == WaitForLift);
}
static void singleDirections(void) {
    EdgeLayout single = all;
    single.single = YES;
    for (int side = 0; side < SideCount; side++) {
        for (int action = AdjustBrightness; action <= AdjustVolume; action++) {
            single.actions[side] = action;
            for (int sign = -1; sign <= 1; sign += 2) {
                for (int position = 3; position <= 7; position++) {
                    EdgeGesture g = {0};
                    double start = position / 10.;
                    Contacts c = raw(2, 1, at(side, start, 0), CGPointZero);
                    assert(!trackGesture(&g, &c, strips, single) && g.phase == Armed && g.action == action);
                    c = raw(2.02, 1, at(side, start + .018 * sign, .002), CGPointZero);
                    assert(!trackGesture(&g, &c, strips, single) && !g.claimed);
                    c = raw(2.06, 1, at(side, start + .077 * sign, .002), CGPointZero);
                    assert(trackGesture(&g, &c, strips, single) == sign && g.claimed && g.side == side);
                    c = raw(2.10, 1, at(side, start + .13 * sign, .003), CGPointZero);
                    assert(trackGesture(&g, &c, strips, single) == sign);
                    c = raw(2.14, 1, at(side, start + .07 * sign, .003), CGPointZero);
                    assert(trackGesture(&g, &c, strips, single) == -sign);
                    c = raw(2.16, 0, CGPointZero, CGPointZero);
                    assert(!trackGesture(&g, &c, strips, single) && g.phase == GestureIdle && !g.claimed);
                }
            }
        }
    }
    for (int i = 0; i < 11; i++) {
        EdgeLayout config = single;
        EdgeGesture g = {0};
        Contacts first = raw(1, 1, at(RightSide, .50, 0), CGPointZero);
        Contacts next = raw(1.05, 1, at(RightSide, .60, 0), CGPointZero);
        switch (i) {
        case 0:
            first = raw(1, 1, CGPointMake(.5, .5), CGPointZero);
            break;
        case 1:
            first = raw(1, 2, at(RightSide, .5, 0), at(RightSide, .65, 0));
            break;
        case 2:
            next.ids[0]++;
            break;
        case 3:
            next = raw(1.05, 1, at(RightSide, .52, -.04), CGPointZero);
            break;
        case 4:
            next.frameTime = 1.4;
            break;
        case 5:
            next.invalid = YES;
            break;
        case 6:
            config.actions[RightSide] = ProtectOnly;
            break;
        case 7:
            config.enabled = NO;
            break;
        case 8:
            next = raw(1.05, 1, at(LeftSide, .68, 0), CGPointZero);
            break;
        case 9:
            next = raw(1.05, 2, at(RightSide, .60, 0), at(RightSide, .72, 0));
            break;
        case 10:
            next = raw(1.05, 1, CGPointMake(.5, .45), CGPointZero);
            break;
        }
        assert(!trackGesture(&g, &first, strips, config));
        assert(!trackGesture(&g, &next, strips, config) && g.phase == WaitForLift && !g.claimed);
    }
    EdgeGesture g = {0};
    for (int j = 0; j < 100; j++) {
        Contacts palm = raw(1 + j * .01, 1, at(RightSide, .40 + (j % 2) * .004, 0), CGPointZero);
        assert(!trackGesture(&g, &palm, strips, single));
    }
    assert(g.phase == WaitForLift);
}
static int writes, starts;
static EdgeAction opened;
static double level;
static LevelStatus result;
static dispatch_semaphore_t reading, proceed;
static LevelStatus mockOpen(LevelDevice *d, EdgeAction a) {
    starts++;
    opened = a;
    d->initial = .5;
    d->backend = a == AdjustBrightness ? ExternalBrightness : SystemVolume;
    if (reading) {
        dispatch_semaphore_signal(reading);
        assert(!dispatch_semaphore_wait(proceed, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
    }
    return result;
}
static LevelStatus mockWrite(LevelDevice *d, double v) {
    assert(unitLevel(v));
    writes++;
    level = v;
    return result;
}
static void sendPair(float x, float u) {
    Touch t[] = {{.state = 4, .ident = 1, .x = x, .y = u},
                 {.state = 4, .ident = 2, .x = x + .02, .y = u + .14}};
    frame(fixturePad->device, t, 2, 0, 0);
}
static void lift(void) {
    frame(fixturePad->device, NULL, 0, 0, 0);
    settleLevels();
}
static void integration(void) {
    beginDevice = mockOpen;
    changeDevice = mockWrite;
    fixturePad->device = (void *)0x432;
    fixturePad->target = 11;
    fixturePad->margin = strips;
    fixturePad->motion = YES;
    configureFixture(all, YES);
    sendPair(.04, .35);
    settleLevels();
    assert(starts == 1 && writes == 0 && opened == AdjustBrightness);
    sendPair(.04, .46);
    settleLevels();
    assert(writes == 1 && level > .5 && displayArea(fixturePad, readContacts(fixturePad)) == 7);
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, 6);
    assert(e);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    assert(route(fixturePad, kCGEventScrollWheel, e, fixturePad->target + 4, now(),
                 readContacts(fixturePad)) == e);
    assert(route(fixturePad, kCGEventScrollWheel, e, fixturePad->target, now(), readContacts(fixturePad)) ==
           NULL);
    sendPair(.45, .48);
    settleLevels();
    assert(writes == 1 && !request.id && fixturePad->contacts.controlScroll &&
           !fixturePad->contacts.adjusting);
    assert(blockFor(fixturePad->contacts, kCGEventRightMouseDown, now()) &&
           displayArea(fixturePad, fixturePad->contacts) == 9);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseChanged);
    assert(!route(fixturePad, kCGEventScrollWheel, e, fixturePad->target, now(), readContacts(fixturePad)));
    lift();
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseEnded);
    assert(!route(fixturePad, kCGEventScrollWheel, e, fixturePad->target, now(), readContacts(fixturePad)));
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, kCGMomentumScrollPhaseBegin);
    assert(!route(fixturePad, kCGEventScrollWheel, e, fixturePad->target, now(), readContacts(fixturePad)));
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    Touch mixed[] = {{.state = 4, .ident = 1, .x = .95, .y = .04},
                     {.state = 4, .ident = 2, .x = .4, .y = .55},
                     {.state = 4, .ident = 3, .x = .56, .y = .6}};
    frame(fixturePad->device, mixed, 3, 0, 0);
    assert(route(fixturePad, kCGEventScrollWheel, e, fixturePad->target, now(), readContacts(fixturePad)) ==
               e &&
           displayArea(fixturePad, fixturePad->contacts) == 5);
    CFRelease(e);
    lift();
    clearWheel(fixturePad);
    sendPair(.91, .6);
    sendPair(.91, .50);
    settleLevels();
    assert(writes == 2 && opened == AdjustVolume && level < .5 &&
           displayArea(fixturePad, fixturePad->contacts) == 8);
    configureFixture((EdgeLayout){0}, NO);
    sendPair(.91, .6);
    settleLevels();
    assert(writes == 2 && !request.id && !fixturePad->contacts.adjusting);
    configureFixture(all, NO);
    sendPair(.91, .73);
    settleLevels();
    assert(writes == 2 && !request.id);
    lift();
    // A held read must never delay frame processing, nor write after lift.
    reading = dispatch_semaphore_create(0);
    proceed = dispatch_semaphore_create(0);
    sendPair(.04, .4);
    assert(!dispatch_semaphore_wait(reading, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
    sendPair(.04, .5);
    frame(fixturePad->device, NULL, 0, 0, 0);
    dispatch_semaphore_signal(proceed);
    settleLevels();
    reading = proceed = nil;
    assert(writes == 2 && !request.id && !session.id);
    result = OutputMuted;
    sendPair(.91, .4);
    sendPair(.91, .5);
    settleLevels();
    assert(writes == 2 && session.reported);
    lift();
    result = LevelOK;
    sendPair(.44, .35);
    sendPair(.04, .36);
    sendPair(.04, .55);
    lift();
    assert(writes == 2);
    sendPair(.04, .32);
    settleLevels();
    result = OutputChanged;
    sendPair(.04, .43);
    settleLevels();
    sendPair(.04, .55);
    settleLevels();
    assert(writes == 3 && session.reported);
    lift();
    configureFixture((EdgeLayout){0}, YES);
    assert(adjustedLevel(AdjustVolume, .5, .5, 1000) <= .681);
    assert(adjustedLevel(AdjustBrightness, .3, .2, -100) > .029);
    assert(adjustedLevel(AdjustBrightness, 0, 0, -100) == 0);
    assert(adjustedLevel(AdjustVolume, .93, .94, 200) == 1);
    // A driver can round the last notch beyond a stroke limit. Continuing
    // in the same direction must never turn that into a reverse step.
    assert(adjustedLevel(AdjustVolume, .5, .69, 1) == .69);
    assert(adjustedLevel(AdjustBrightness, .7, .24, -1) == .24);
    assert(adjustedLevel(AdjustVolume, .5, .90, -1) == .90 - 1. / 16.);
}
// The worker owns the shared outputs. A stationary palm or a settings edit on
// the other pad cannot cancel a recognised adjustment.
static void alternatingPads(void) {
    result = LevelOK;
    PadState *peer = &pads[BuiltInPad];
    peer->device = (void *)0x987;
    peer->target = 12;
    peer->motion = YES;
    peer->margin = strips;
    EdgeLayout single = all;
    single.single = single.haptics = YES;
    configureFixture(all, YES);
    os_unfair_lock_lock(&lock);
    configureLevelsLocked(peer, single, YES);
    os_unfair_lock_unlock(&lock);
    int w = writes, n = starts;
    Touch f = {.ident = 1, .state = 4, .x = .92, .y = .40};
    frame(peer->device, &f, 1, 0, 0);
    settleLevels();
    assert(writes == w && starts == n && !request.id);
    sendPair(.04, .32);
    sendPair(.04, .42);
    settleLevels();
    w++;
    assert(writes == w && opened == AdjustBrightness && request.owner == fixturePad);
    uint64_t active = request.id;
    frame(peer->device, &f, 1, 0, 0);
    f.y = .50;
    frame(peer->device, &f, 1, 0, 0);
    settleLevels();
    assert(request.id == active && writes == w && peer->gesture.phase == WaitForLift);
    frame(peer->device, NULL, 0, 0, 0);
    assert(request.id == active);
    lift();
    f.y = .41;
    frame(peer->device, &f, 1, 0, 0);
    f.y = .50;
    frame(peer->device, &f, 1, 0, 0);
    settleLevels();
    w++;
    assert(writes == w && opened == AdjustVolume && request.owner == peer && request.haptics);
    active = request.id;
    sendPair(.03, .26);
    configureFixture((EdgeLayout){0}, YES);
    assert(request.id == active && liveStroke == active);
    f.y = .56;
    frame(peer->device, &f, 1, 0, 0);
    settleLevels();
    w++;
    assert(writes == w && session.value == .625);
    frame(peer->device, NULL, 0, 0, 0);
    settleLevels();
    assert(!request.id && !liveStroke && !session.id);
    // Merely landing two fingers does not reserve the output indefinitely.
    lift();
    configureFixture(all, YES);
    sendPair(.03, .36);
    settleLevels();
    assert(!request.steps && request.owner == fixturePad);
    f.y = .6;
    frame(peer->device, &f, 1, 0, 0);
    f.y = .51;
    frame(peer->device, &f, 1, 0, 0);
    settleLevels();
    w++;
    assert(writes == w && request.owner == peer && level < .5);
    sendPair(.03, .54);
    settleLevels();
    assert(writes == w && request.owner == peer);
    silenceLevels();
    settleLevels();
    assert(!request.id && !liveStroke && !session.id);
    f.y = .42;
    frame(peer->device, &f, 1, 0, 0);
    assert(writes == w && !request.id);
}
static int packets;
static IOReturn cancelDuringQuery(CFTypeRef channel, uint32_t address, uint32_t key, void *bytes,
                                  uint32_t n) {
    assert(channel == kCFBooleanTrue && address == 0x37 && key == 0x51 && n == 4);
    assert(liveStroke);
    liveStroke = 0;
    packets++;
    return kIOReturnSuccess;
}
static IOReturn unexpectedRead(CFTypeRef channel, uint32_t address, uint32_t key, void *bytes, uint32_t n) {
    abort();
}
static IOReturn capture(CFTypeRef d, uint32_t address, uint32_t key, void *bytes, uint32_t n) {
    assert(d == kCFBooleanTrue && address == 0x37 && key == 0x51 && n == 6);
    uint8_t *p = bytes;
    assert(p[0] == 0x84 && p[1] == 0x03 && p[2] == 0x10 && p[3] == 0 && p[4] == 42 &&
           !packetXor(0x6e ^ 0x51, p, 6));
    packets++;
    return kIOReturnSuccess;
}
static void luminance(void) {
    LevelDevice d = {0};
    uint8_t bytes[] = {0x6e, 0x88, 0x02, 0, 0x10, 0, 0, 100, 0, 42, 0};
    bytes[10] = packetXor(0x50, bytes, 10);
    assert(readLuminancePacket(&d, bytes, 11) && d.maximum == 100 && d.initial == .42);
    assert(!readLuminancePacket(&d, NULL, 11));
    bytes[1] = 0x08;
    bytes[10] = packetXor(0x50, bytes, 10);
    assert(!readLuminancePacket(&d, bytes, 11));
    bytes[1] = 0x88;
    bytes[10] = packetXor(0x50, bytes, 10);
    assert(!readLuminancePacket(&d, bytes, 10));
    bytes[4] ^= 1;
    assert(!readLuminancePacket(&d, bytes, 11));
    bytes[4] ^= 1;
    bytes[9] = 120;
    bytes[10] = packetXor(0x50, bytes, 10);
    assert(!readLuminancePacket(&d, bytes, 11));
    displayAPI.send = capture;
    d.channel = kCFBooleanTrue;
    assert(!setLuminance(&d, -1) && !setLuminance(&d, NAN) && !setLuminance(&d, 1.01));
    assert(setLuminance(&d, .42) && packets == 1);
    displayAPI.send = cancelDuringQuery;
    displayAPI.read = unexpectedRead;
    d.stroke = 72;
    assert(!getLuminance(&d) && packets == 1);
    liveStroke = d.stroke;
    assert(!getLuminance(&d) && packets == 2 && !liveStroke);
}
int main(void) {
    @autoreleasepool {
        fixturePad->margin = marginsFromControls(.20, .20, 0, 0);
        directions();
        rejection();
        singleDirections();
        integration();
        alternatingPads();
        luminance();
        puts("PASS one/two fingers, mid-edge starts, four strips, both actions & directions, dual-device "
             "ownership, palm/drag rejection, inertia, output changes, "
             "stale reads, DDC packet validation");
    }
    return 0;
}
