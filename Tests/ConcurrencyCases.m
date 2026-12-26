// Two independent callback queues, one worker and a delayed main queue.
// No physical device, event tap, system write or haptic is used.
#define main appMain
#include "Guard.m"
#undef main
#include "LevelWorkerFixture.h"

static const PadOptions options = {
    .enabled = YES,
    .motion = YES,
    .width = {15, 15},
    .layout = {.enabled = YES, .actions = {AdjustBrightness, AdjustVolume}, .haptics = YES}};

static int writes, notifications;
static BOOL invalidResult;
static uint64_t shownStroke;
static LevelStatus shownStatus;
static LevelStatus openFixture(LevelDevice *d, EdgeAction action) {
    assert(d->stroke && (action == AdjustVolume || action == AdjustBrightness));
    d->initial = .5;
    d->backend = action == AdjustVolume ? SystemVolume : ExternalBrightness;
    return LevelOK;
}
static LevelStatus writeFixture(LevelDevice *d, double value) {
    assert(unitLevel(value) && d->stroke);
    writes++;
    if (invalidResult)
        d->applied = NAN;
    return LevelOK;
}
static void drain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        done = YES;
    });
    double deadline = now() + 2;
    while (!done && now() < deadline)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .01, true);
    assert(done);
}
static void pair(PadState *p, int id, float x, float y) {
    Touch t[] = {{.ident = id, .state = 4, .x = x, .y = y},
                 {.ident = id + 1, .state = 4, .x = x + .02f, .y = y + .14f}};
    frame(p, t, 2, 0, 0);
}
static uint64_t move(PadState *p) {
    int before = writes;
    pair(p, 1, .04f, .30f);
    pair(p, 1, .04f, .40f);
    settleLevels();
    assert(request.owner == p && request.id && writes == before + 1);
    return request.id;
}
static void lift(PadState *p) {
    frame(p, NULL, 0, 0, 0);
    settleLevels();
    assert(!request.id && !liveStroke && !session.id);
}
static void delayedFeedback(void) {
    PadState *a = &pads[ExternalPad], *b = &pads[BuiltInPad];
    levelFeedback = ^(LevelRequest r, LevelStatus status, double value, BOOL native, BOOL changed) {
        assert(NSThread.isMainThread && unitLevel(value));
        assert(changed == (status == LevelOK) && !native);
        assert(!shouldPulse(r, status, changed, now()));
        notifications++;
        shownStroke = r.id;
        shownStatus = status;
    };
    // The last successful step can still show its value after a quick lift.
    uint64_t first = move(a);
    lift(a);
    drain();
    assert(notifications == 1 && shownStroke == first && shownStatus == LevelOK);

    // Both pads have finished before the main queue catches up.
    move(a);
    lift(a);
    uint64_t last = move(b);
    lift(b);
    drain();
    assert(notifications == 2 && shownStroke == last);

    // Disabling and immediately re-enabling must invalidate queued results.
    move(a);
    lift(a);
    silenceLevels();
    applyPadOptions(a, options, YES);
    applyPadOptions(b, options, YES);
    drain();
    assert(notifications == 2);

    // Failure is reported once while held. A cancelled failure stays silent.
    invalidResult = YES;
    last = move(a);
    int count = writes;
    pair(a, 1, .04f, .52f);
    settleLevels();
    drain();
    assert(notifications == 3 && shownStroke == last && shownStatus == LevelFailed && count == writes);
    lift(a);
    move(b);
    lift(b);
    drain();
    assert(notifications == 3);
    invalidResult = NO;
    levelFeedback = nil;

    // The controller can omit the empty frame between unrelated fingers.
    move(a);
    assert(readContacts(a).controlScroll);
    Touch remaining = {.ident = 2, .state = 4, .x = .45f, .y = .55f};
    frame(a, &remaining, 1, 0, 0);
    assert(readContacts(a).controlScroll && !liveStroke);
    pair(a, 8, .45f, .51f);
    Contacts c = readContacts(a);
    assert(!c.controlScroll && !c.clickUntil && !blockFor(c, kCGEventScrollWheel, now()));
    lift(a);
}

enum { Iterations = 2500 };
static void simultaneousCallbacks(void) {
    dispatch_group_t group = dispatch_group_create();
    dispatch_semaphore_t ready = dispatch_semaphore_create(0), start = dispatch_semaphore_create(0);
    for (int k = 0; k < PadCount; k++) {
        PadState *p = &pads[k];
        dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            dispatch_semaphore_signal(ready);
            dispatch_semaphore_wait(start, DISPATCH_TIME_FOREVER);
            for (int i = 0; i < Iterations; i++) {
                float x = i % 2 ? .04f : .91f;
                pair(p, i, x, .30f);
                pair(p, i, x, .42f);
                pair(p, i, .43f, i % 7 ? .45f : NAN);
                frame(p, NULL, 0, 0, 0);
            }
        });
    }
    for (int k = 0; k < PadCount; k++)
        assert(!dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
    for (int k = 0; k < PadCount; k++)
        dispatch_semaphore_signal(start);
    for (int i = 0; i < Iterations; i++) {
        PadState *p = &pads[i % PadCount];
        PadOptions edited = options;
        edited.width[LeftSide] = i % 41;
        edited.motion = i % 5 != 0;
        applyPadOptions(p, edited, YES);
        Contacts c = readContacts(p);
        assert(c.count >= 0 && c.count <= MaxContacts && (!c.invalid || !c.count));
        assert(c.edge == __builtin_popcount(c.edgeMask) && c.edge <= c.count);
    }
    assert(!dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)));
    silenceLevels();
    settleLevels();
    drain();
    assert(!workerScheduled && !liveStroke && !request.id && !session.id && !lastLevelPad);
    for (int k = 0; k < PadCount; k++)
        assert(!readContacts(&pads[k]).count && !pads[k].layout.enabled);
}
int main(void) {
    @autoreleasepool {
        beginDevice = openFixture;
        changeDevice = writeFixture;
        for (int k = 0; k < PadCount; k++) {
            pads[k].device = &pads[k];
            pads[k].target = k + 1;
            pads[k].canPulse = YES;
            applyPadOptions(&pads[k], options, YES);
        }
        delayedFeedback();
        simultaneousCallbacks();
        printf("PASS delayed feedback, replaced fingers, %d concurrent frames and %d settings edits\n",
               PadCount * 4 * Iterations, Iterations);
    }
    return 0;
}
