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
static PadState *lastLevelPad; // Protected by the contact lock, as is nextStroke.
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
    if (lastLevelPad == ctx)
        lastLevelPad = NULL;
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
    if (g->claimed) {
        // A pair may lift in successive frames. Only the original fingers can
        // retain the wheel stream, even when the hardware skips an empty frame.
        if (c->invalid || c->count > (ctx->layout.single ? 1 : 2))
            g->claimed = NO;
        for (int i = 0; i < c->count && g->claimed; i++)
            if (c->ids[i] != g->ids[0] && (ctx->layout.single || c->ids[i] != g->ids[1]))
                g->claimed = NO;
    }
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
        request = (LevelRequest){.id = ++nextStroke,
                                 .action = g->action,
                                 .changed = c->frameTime,
                                 .owner = ctx,
                                 .haptics = ctx->layout.haptics,
                                 .single = ctx->layout.single};
        lastLevelPad = ctx;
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
static double minimumLevel(EdgeAction action) { return action == AdjustBrightness ? .03 : 0; }
static double strokeBound(EdgeAction action, double base, int direction) {
    // Keep upward travel per stroke moderate, particularly on headphones.
    if (direction > 0)
        return fmin(1, base + (action == AdjustVolume ? .18 : .45));
    return fmax(fmin(minimumLevel(action), base), base - .45);
}
static double adjustedLevel(EdgeAction action, double base, double previous, int steps) {
    // Apply only the limit in the direction of travel. A hardware notch
    // that overshot a limit must not make the next step reverse direction.
    double target = previous + steps / 16.;
    double bound = strokeBound(action, base, steps);
    return steps > 0 ? fmax(previous, fmin(bound, target)) : fmin(previous, fmax(bound, target));
}

typedef struct {
    uint64_t id;
    LevelDevice device;
    LevelStatus status;
    int applied;
    double value, nextWrite;
    int limitDirection;
    double lastLimitAttempt;
    BOOL reported;
} LevelSession;
static LevelSession session; // Serial queue only.
static LevelStatus (*beginDevice)(LevelDevice *, EdgeAction) = openLevel;
static LevelStatus (*changeDevice)(LevelDevice *, double) = writeLevel;

// The following functions run on levelQueue. Snapshot the request again after
// hardware access or rate limiting, since a lift or another pad may have won.
static LevelRequest latestRequest(void) {
    os_unfair_lock_lock(&lock);
    LevelRequest r = request;
    os_unfair_lock_unlock(&lock);
    return r;
}
static void startSession(LevelRequest r) {
    closeLevel(&session.device);
    session = (LevelSession){.id = r.id};
    if (!r.id)
        return;
    session.device.stroke = r.id;
    session.status = beginDevice(&session.device, r.action);
    if (session.status == LevelOK && !unitLevel(session.device.initial)) {
        session.status = LevelFailed;
        return;
    }
    // A media key during a single-finger hold can release hidden pointer travel.
    if (r.single)
        session.device.directOnly = YES;
    session.value = session.device.initial;
}
static LevelStatus acknowledgeLimit(LevelRequest r, int direction) {
    // One tap per push against the stop. A pause, reversal or new gesture
    // re-arms it, even when no device value has changed.
    BOOL continuing = session.limitDirection == direction && r.changed - session.lastLimitAttempt < .30;
    session.limitDirection = direction;
    session.lastLimitAttempt = r.changed;
    if (continuing)
        return LevelOK;
    LevelDevice *d = &session.device;
    LevelStatus status = confirmLimit(d, session.value, r.changed);
    if (!stillLive(d))
        return LevelOK;
    if (status != LevelOK)
        return status;
    if (direction > 0)
        return session.value >= 1 - .0001 ? LevelMaximum : StrokeLimit;
    double lowest = deviceLevel(d, minimumLevel(r.action));
    return session.value <= lowest + .0001 ? LevelMinimum : StrokeLimit;
}
static LevelStatus applyStep(LevelRequest r, int direction, BOOL *changed) {
    LevelDevice *d = &session.device;
    if (!stillLive(d))
        return LevelOK;
    double stop = deviceLevel(d, strokeBound(r.action, d->initial, direction));
    if ((stop - session.value) * direction <= .0001)
        return acknowledgeLimit(r, direction);
    session.limitDirection = 0;
    // Collapse stale samples. One notch means one action and at most one pulse.
    double value = adjustedLevel(r.action, d->initial, session.value, direction);
    if (d->muted && direction > 0)
        value = .05;
    d->previous = session.value;
    d->applied = value;
    LevelStatus status = changeDevice(d, value);
    session.nextWrite = now() + (d->backend == ExternalBrightness ? .045 : .032);
    if (status != LevelOK)
        return status;
    if (!unitLevel(d->applied))
        return LevelFailed;
    *changed = (d->applied - session.value) * direction > .0001;
    session.value = d->applied;
    return LevelOK;
}
static void reportStep(LevelRequest r, LevelStatus status, BOOL changed) {
    double shown = session.value;
    BOOL nativeHUD = session.device.systemHUD;
    int limitDirection = isLevelLimit(status) ? session.limitDirection : 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!levelFeedback || now() - r.changed >= .35)
            return;
        // A quick lift can still show a confirmed value or limit. Suppress
        // stale stops after reversal, reconnect, settings edits or a new stroke.
        os_unfair_lock_lock(&lock);
        BOOL reversed = request.id == r.id && ((limitDirection > 0 && request.steps < r.steps) ||
                                               (limitDirection < 0 && request.steps > r.steps));
        BOOL current = lastLevelPad == r.owner && nextStroke == r.id && !reversed &&
                       (changed || limitDirection || request.id == r.id);
        os_unfair_lock_unlock(&lock);
        if (current)
            levelFeedback(r, status, shown, nativeHUD, changed);
    });
}
static void processSession(void) {
    double delay = session.nextWrite - now();
    if (delay > 0)
        usleep((useconds_t)(fmin(delay, .050) * 1e6));
    LevelRequest r = latestRequest();
    if (r.id != session.id || r.steps == session.applied)
        return;
    int direction = r.steps > session.applied ? 1 : -1;
    session.applied = r.steps;
    if (now() - r.changed >= .20 || session.reported)
        return;
    session.device.systemHUD = NO;
    BOOL changed = NO;
    LevelStatus status = session.status == LevelOK ? applyStep(r, direction, &changed) : session.status;
    // A limit is feedback, not a failed session. Reversing must work immediately.
    session.reported = status != LevelOK && !isLevelLimit(status);
    if (session.reported)
        session.status = status;
    if (changed || status != LevelOK)
        reportStep(r, status, changed);
}
static void pumpLevels(void) {
    @autoreleasepool {
        LevelRequest r = latestRequest();
        if (r.id != session.id)
            startSession(r);
        if (r.id)
            processSession();
        os_unfair_lock_lock(&lock);
        workerScheduled = NO;
        if (request.id != session.id || request.steps != session.applied)
            signalLevelsLocked();
        os_unfair_lock_unlock(&lock);
    }
}
