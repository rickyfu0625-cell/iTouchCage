// No physical output. Exercise the per-device actuator using disposable
// handles, including a release or disconnect during the asynchronous open.
#define main otherMain
#include "Guard.m"
#undef main

static int creates, opens, firings, closes, fallback;
static uint64_t expected;
static BOOL busy, unsupported, liftOnOpen, switched;
static CFTypeRef fakeCreate(uint64_t identifier) {
    assert(expected && identifier == expected);
    creates++;
    return CFRetain(kCFBooleanTrue);
}
static IOReturn fakeOpen(CFTypeRef handle, UInt32 options) {
    assert(handle == kCFBooleanTrue && !options);
    opens++;
    if (liftOnOpen)
        liveStroke = 0;
    if (switched)
        request.owner->actuatorID++;
    return busy ? kIOReturnBusy : kIOReturnSuccess;
}
static IOReturn fakeActuate(CFTypeRef handle, SInt32 wave, UInt32 mode, Float32 x, Float32 y) {
    assert(handle == kCFBooleanTrue && wave == 6 && !mode && !x && !y);
    assert(liveStroke && request.owner->actuatorID == expected);
    firings++;
    return unsupported ? kIOReturnUnsupported : kIOReturnSuccess;
}
static IOReturn fakeClose(CFTypeRef handle) {
    assert(handle == kCFBooleanTrue);
    closes++;
    return kIOReturnSuccess;
}
static void fakeStandard(void) {
    assert(NSThread.isMainThread);
    fallback++;
}
static void prepare(PadKind k) {
    PadState *p = &pads[k];
    p->actuatorID = expected = 2000 + k;
    p->canPulse = YES;
    p->device = p;
    p->enabled = p->motion = YES;
    p->gesture.phase = Adjusting;
    p->contacts.count = 1;
    p->contacts.adjusting = AdjustVolume;
    request = (LevelRequest){
        .id = ++nextStroke, .action = AdjustVolume, .owner = p, .haptics = YES, .steps = 1, .changed = now()};
    liveStroke = request.id;
}
static void drain(void) {
    if (pulseQueue)
        dispatch_sync(pulseQueue, ^{
                      });
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, .005, false);
}
int main(void) {
    @autoreleasepool {
        filtering = YES;
        performPulse = fakeStandard;
        actuator = (HapticAPI){fakeCreate, fakeOpen, fakeActuate, fakeClose};
        for (int i = 0; i < 8; i++) {
            prepare(i % 2 ? BuiltInPad : ExternalPad);
            request.single = (i % 4 < 2);
            request.owner->contacts.count = request.single ? 1 : 2;
            request.steps = (i % 3) - 1;
            assert(shouldPulse(request, LevelOK, YES, now()));
            deliverPulse(request);
            drain();
            assert(firings == i + 1 && opens == firings && creates == opens && closes == firings &&
                   fallback == 0);
        }
        prepare(BuiltInPad);
        assert(!shouldPulse(request, LevelOK, NO, now()));
        assert(shouldPulse(request, LevelMinimum, NO, now()) && shouldPulse(request, LevelMaximum, NO, now()));
        assert(!shouldPulse(request, OutputChanged, YES, now()));
        assert(!shouldPulse(request, LevelOK, YES, request.changed + .25));
        request.haptics = NO;
        assert(!shouldPulse(request, LevelOK, YES, now()));
        assert(!shouldPulse(request, LevelMaximum, NO, now()));
        assert(!strongTap(actuator, request, expected));
        assert(creates == 8 && firings == 8);
        prepare(BuiltInPad);
        request.owner->contacts.count = 0;
        assert(!strongTap(actuator, request, expected));
        prepare(BuiltInPad);
        busy = YES;
        deliverPulse(request);
        drain();
        assert(creates == 9 && opens == 9 && firings == 8 && closes == 8 && fallback == 1);
        busy = NO;
        prepare(BuiltInPad);
        unsupported = YES;
        deliverPulse(request);
        drain();
        assert(creates == 10 && opens == 10 && firings == 9 && closes == 9 && fallback == 2);
        unsupported = NO;
        prepare(BuiltInPad);
        liftOnOpen = YES;
        deliverPulse(request);
        drain();
        assert(creates == 11 && firings == 9 && closes == 10 && !liveStroke && fallback == 2);
        liftOnOpen = NO;
        prepare(ExternalPad);
        switched = YES;
        deliverPulse(request);
        drain();
        assert(creates == 12 && firings == 9 && closes == 11 && fallback == 2);
        switched = NO;
        prepare(ExternalPad);
        LevelRequest stale = request;
        prepare(BuiltInPad);
        assert(!strongTap(actuator, stale, stale.owner->actuatorID));
        assert(!strongTap(actuator, request, 0));
        assert(!strongTap(actuator, request, expected + 7));
        assert(creates == 12 && firings == 9);
        actuator.actuate = NULL;
        deliverPulse(request);
        assert(fallback == 3 && creates == 12);
        request.owner->actuatorID = 0;
        deliverPulse(request);
        assert(fallback == 4 && creates == 12);
        puts("PASS one firm tap per confirmed step, pad targeting, failure fallback, disable, release and "
             "reconnect. Hardware mocked.");
    }
    return 0;
}
