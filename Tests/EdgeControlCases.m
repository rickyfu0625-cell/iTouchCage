// Drive the real recognizer, worker and scroll routing. Never open actual
// hardware, install event taps or post synthetic events to the user's session.
#define main appMain
#include "Guard.m"
#undef main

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
                assert(!trackGesture(&g, &c, strips, layout) && g.phase == BothDown);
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
static void settle(void) {
    for (int i = 0; i < 10; i++) {
        dispatch_sync(levelQueue, ^{
                      });
        os_unfair_lock_lock(&lock);
        BOOL pending = workerScheduled;
        os_unfair_lock_unlock(&lock);
        if (!pending)
            return;
    }
    assert(!"worker failed to settle");
}
static void sendPair(float x, float u) {
    Touch t[] = {{.state = 4, .ident = 1, .x = x, .y = u},
                 {.state = 4, .ident = 2, .x = x + .02, .y = u + .14}};
    frame(pad, t, 2, 0, 0);
}
static void lift(void) {
    frame(pad, NULL, 0, 0, 0);
    settle();
}
static void integration(void) {
    beginDevice = mockOpen;
    changeDevice = mockWrite;
    pad = (void *)0x432;
    target = 11;
    margin = strips;
    includeMotion = YES;
    configureLevels(all, YES);
    sendPair(.04, .35);
    settle();
    assert(starts == 1 && writes == 0 && opened == AdjustBrightness);
    sendPair(.04, .46);
    settle();
    assert(writes == 1 && level > .5 && displayArea(readContacts()) == 7);
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, 6);
    assert(e);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    assert(route(kCGEventScrollWheel, e, target + 4, now(), readContacts()) == e);
    assert(route(kCGEventScrollWheel, e, target, now(), readContacts()) == NULL);
    sendPair(.45, .48);
    settle();
    assert(writes == 1 && !request.id && current.controlScroll && !current.adjusting);
    assert(blockFor(current, kCGEventRightMouseDown, now()) && displayArea(current) == 9);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseChanged);
    assert(!route(kCGEventScrollWheel, e, target, now(), readContacts()));
    lift();
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseEnded);
    assert(!route(kCGEventScrollWheel, e, target, now(), readContacts()));
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, kCGMomentumScrollPhaseBegin);
    assert(!route(kCGEventScrollWheel, e, target, now(), readContacts()));
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, 0);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    Touch mixed[] = {{.state = 4, .ident = 1, .x = .95, .y = .04},
                     {.state = 4, .ident = 2, .x = .4, .y = .55},
                     {.state = 4, .ident = 3, .x = .56, .y = .6}};
    frame(pad, mixed, 3, 0, 0);
    assert(route(kCGEventScrollWheel, e, target, now(), readContacts()) == e && displayArea(current) == 5);
    CFRelease(e);
    lift();
    clearWheel();
    sendPair(.91, .6);
    sendPair(.91, .50);
    settle();
    assert(writes == 2 && opened == AdjustVolume && level < .5 && displayArea(current) == 8);
    configureLevels((EdgeLayout){0}, NO);
    sendPair(.91, .6);
    settle();
    assert(writes == 2 && !request.id && !current.adjusting);
    configureLevels(all, NO);
    sendPair(.91, .73);
    settle();
    assert(writes == 2 && !request.id);
    lift();
    // A held read must never delay frame processing, nor write after lift.
    reading = dispatch_semaphore_create(0);
    proceed = dispatch_semaphore_create(0);
    sendPair(.04, .4);
    assert(!dispatch_semaphore_wait(reading, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
    sendPair(.04, .5);
    frame(pad, NULL, 0, 0, 0);
    dispatch_semaphore_signal(proceed);
    settle();
    reading = proceed = nil;
    assert(writes == 2 && !request.id && !session.id);
    result = OutputMuted;
    sendPair(.91, .4);
    sendPair(.91, .5);
    settle();
    assert(writes == 2 && session.reported);
    lift();
    result = LevelOK;
    sendPair(.44, .35);
    sendPair(.04, .36);
    sendPair(.04, .55);
    lift();
    assert(writes == 2);
    sendPair(.04, .32);
    settle();
    result = OutputChanged;
    sendPair(.04, .43);
    settle();
    sendPair(.04, .55);
    settle();
    assert(writes == 3 && session.reported);
    lift();
    configureLevels((EdgeLayout){0}, YES);
    assert(adjustedLevel(AdjustVolume, .5, .5, 1000) <= .681);
    assert(adjustedLevel(AdjustBrightness, .3, .2, -100) > .029);
    assert(adjustedLevel(AdjustBrightness, 0, 0, -100) == 0);
    assert(adjustedLevel(AdjustVolume, .93, .94, 200) == 1);
}
static int packets;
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
}
int main(void) {
    @autoreleasepool {
        directions();
        rejection();
        integration();
        luminance();
        puts("PASS four strips, both actions & directions, palm/drag rejection, inertia, output changes, "
             "stale reads, DDC packet validation");
    }
    return 0;
}
