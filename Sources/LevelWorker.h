// One latest intent and one serial worker. Slow monitor replies never hold the
// touch lock, stall the event tap, or queue a succession of obsolete writes.
typedef struct {
    uint64_t id;
    EdgeAction action;
    int steps;
    double changed;
    PadState *owner;
    BOOL haptics, single;
} LevelRequest;
static LevelRequest request;
static uint64_t nextStroke;
static BOOL workerScheduled;
static dispatch_queue_t levelQueue;
static void (^levelFeedback)(LevelRequest, LevelStatus, double, BOOL, BOOL);
static void pumpLevels(void);

static void signalLevelsLocked(void) {
    if (workerScheduled)
        return;
    workerScheduled = YES;
    dispatch_async(levelQueue, ^{
        pumpLevels();
    });
}
static void cancelLevelsLocked(PadState *ctx) {
    if (!request.id || request.owner != ctx)
        return;
    liveStroke = 0;
    request = (LevelRequest){0};
    signalLevelsLocked();
}
static void configureLevelsLocked(PadState *ctx, EdgeLayout config, BOOL reset) {
    if (!reset && sameLayout(config, ctx->layout))
        return;
    if (config.enabled && !levelQueue)
        levelQueue = dispatch_queue_create("org.itouchcage.levels", DISPATCH_QUEUE_SERIAL);
    ctx->layout = config;
    Contacts *c = &ctx->contacts;
    ctx->gesture = (EdgeGesture){.phase = (c->count || c->invalid) ? WaitForLift : GestureIdle};
    c->adjusting = ProtectOnly;
    c->controlScroll = NO;
    cancelLevelsLocked(ctx);
}
static void silenceLevels(void) {
    os_unfair_lock_lock(&lock);
    for (int i = 0; i < PadCount; i++)
        configureLevelsLocked(&pads[i], (EdgeLayout){0}, NO);
    os_unfair_lock_unlock(&lock);
}
static void observeControlsLocked(PadState *ctx, Contacts *c) {
    if (!ctx->layout.enabled)
        return;
    EdgeGesture *g = &ctx->gesture;
    int delta = trackGesture(g, c, ctx->margin, ctx->layout);
    if (c->count >= 3 || c->invalid || (ctx->layout.single && (c->count != 1 || c->ids[0] != g->ids[0])))
        g->claimed = NO;
    c->controlScroll = g->claimed;
    // Once one finger has changed a level, a slight drift across the
    // boundary stops adjustments, but must not kick the pointer back into
    // motion. Keep just that finger captured through its lift.
    if (ctx->layout.single && g->claimed)
        c->until = c->frameTime + .15;
    if (c->controlScroll || (!c->count && ctx->contacts.controlScroll)) {
        c->clickUntil = fmax(c->clickUntil, c->frameTime + .13);
        c->centerTapThrough = 0;
    }
    if (g->phase != Armed && g->phase != Adjusting) {
        cancelLevelsLocked(ctx);
        return;
    }
    // A stationary hand on the other pad cannot cancel or own an adjustment.
    // Once movement is accepted, only its originating pad may write until lift.
    if (request.id && request.owner != ctx) {
        if (!delta)
            return;
        if (request.owner->gesture.phase == Adjusting && c->frameTime - request.changed < .4) {
            cancelGesture(g);
            return;
        }
        cancelGesture(&request.owner->gesture);
        cancelLevelsLocked(request.owner);
    }
    if (!request.id) {
        // Don't query a monitor for ordinary single-finger palm rests.
        if (ctx->layout.single && !delta)
            return;
        request = (LevelRequest){++nextStroke,        g->action,         0, c->frameTime, ctx,
                                 ctx->layout.haptics, ctx->layout.single};
        liveStroke = request.id;
        signalLevelsLocked();
    }
    if (g->phase == Adjusting)
        c->adjusting = g->action;
    if (delta) {
        request.steps += delta;
        request.changed = c->frameTime;
        signalLevelsLocked();
    }
}
static double adjustedLevel(EdgeAction action, double base, double previous, int steps) {
    // Keep upward travel per stroke moderate, particularly on headphones.
    double high = fmin(1, base + (action == AdjustVolume ? .18 : .45));
    double floorLevel = action == AdjustBrightness ? .03 : 0;
    double low = fmax(fmin(floorLevel, base), base - .45);
    return fmin(high, fmax(low, previous + steps / 16.));
}

typedef struct {
    uint64_t id;
    LevelDevice device;
    LevelStatus status;
    int applied;
    double value, nextWrite;
    BOOL reported;
} LevelSession;
static LevelSession session; // Serial queue only.
static LevelStatus (*beginDevice)(LevelDevice *, EdgeAction) = openLevel;
static LevelStatus (*changeDevice)(LevelDevice *, double) = writeLevel;

static void pumpLevels(void) {
    @autoreleasepool {
        os_unfair_lock_lock(&lock);
        LevelRequest r = request;
        os_unfair_lock_unlock(&lock);
        if (r.id != session.id) {
            closeLevel(&session.device);
            session = (LevelSession){.id = r.id};
            if (r.id) {
                session.status = beginDevice(&session.device, r.action);
                session.device.stroke = r.id;
                // Keep a one-finger drag on the direct device path from its
                // first tick. Media-key posts may disturb the active pointer
                // hold and reintroduce raw travel on the built-in pad.
                if (r.single)
                    session.device.directOnly = YES;
                session.value = session.device.initial;
            }
        }
        if (r.id) {
            // Coalesce movement while the output is opening or rate limited.
            double delay = session.nextWrite - now();
            if (delay > 0)
                usleep((useconds_t)(fmin(delay, .050) * 1e6));
            os_unfair_lock_lock(&lock);
            BOOL live = request.id == r.id;
            if (live)
                r = request;
            os_unfair_lock_unlock(&lock);
            if (live && r.steps != session.applied) {
                int delta = r.steps - session.applied;
                session.applied = r.steps;
                if (now() - r.changed < .20 && !session.reported) {
                    BOOL changed = NO;
                    LevelDevice *d = &session.device;
                    d->systemHUD = NO;
                    if (session.status == LevelOK) {
                        // Collapse stale samples. One applied notch always means one
                        // hardware action and at most one tactile response.
                        int direction = delta > 0 ? 1 : -1;
                        double value = adjustedLevel(r.action, d->initial, session.value, direction);
                        if (d->muted && direction > 0)
                            value = .05;
                        if (fabs(value - session.value) > .0001 && stillLive(d)) {
                            d->previous = session.value;
                            d->applied = value;
                            session.status = changeDevice(d, value);
                            if (session.status == LevelOK && unitLevel(d->applied)) {
                                changed = (d->applied - session.value) * direction > .0001;
                                session.value = d->applied;
                            }
                        }
                        session.nextWrite = now() + (d->backend == ExternalBrightness ? .045 : .032);
                    }
                    LevelStatus status = session.status;
                    double shown = session.value;
                    BOOL nativeHUD = d->systemHUD;
                    session.reported = status != LevelOK;
                    if (changed || status != LevelOK) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            if (levelFeedback && now() - r.changed < .35)
                                levelFeedback(r, status, shown, nativeHUD, changed);
                        });
                    }
                }
            }
        }
        os_unfair_lock_lock(&lock);
        workerScheduled = NO;
        if (request.id != session.id || request.steps != session.applied)
            signalLevelsLocked();
        os_unfair_lock_unlock(&lock);
    }
}
