// One latest intent and one serial worker. Slow monitor replies never hold the
// touch lock, stall the event tap, or queue a succession of obsolete writes.
typedef struct {
    uint64_t id;
    EdgeAction action;
    int steps;
    double changed;
} LevelRequest;
static EdgeGesture gesture;
static EdgeLayout activeLayout;
static LevelRequest request;
static uint64_t nextStroke;
static BOOL workerScheduled;
static dispatch_queue_t levelQueue;
static void (^levelFeedback)(EdgeAction, LevelStatus, double);
static void pumpLevels(void);

static void signalLevelsLocked(void) {
    if (workerScheduled)
        return;
    workerScheduled = YES;
    dispatch_async(levelQueue, ^{
        pumpLevels();
    });
}
static void cancelLevelsLocked(void) {
    if (!request.id)
        return;
    request = (LevelRequest){0};
    signalLevelsLocked();
}
static void configureLevelsLocked(EdgeLayout config, BOOL reset) {
    if (reset || !sameLayout(config, activeLayout)) {
        if (config.enabled && !levelQueue)
            levelQueue = dispatch_queue_create("org.itouchcage.levels", DISPATCH_QUEUE_SERIAL);
        activeLayout = config;
        gesture = (EdgeGesture){.phase = (current.count || current.invalid) ? WaitForLift : GestureIdle};
        current.adjusting = ProtectOnly;
        current.controlScroll = NO;
        cancelLevelsLocked();
    }
}
static void configureLevels(EdgeLayout config, BOOL reset) {
    os_unfair_lock_lock(&lock);
    configureLevelsLocked(config, reset);
    os_unfair_lock_unlock(&lock);
}
static void observeControlsLocked(Contacts *c) {
    if (!activeLayout.enabled)
        return;
    int delta = trackGesture(&gesture, c, margin, activeLayout);
    if (c->count >= 3 || c->invalid)
        gesture.claimed = NO;
    c->controlScroll = gesture.claimed;
    if (c->controlScroll || (!c->count && current.controlScroll)) {
        c->clickUntil = fmax(c->clickUntil, c->frameTime + .13);
        c->centerTapThrough = 0;
    }
    if (gesture.phase != BothDown && gesture.phase != Adjusting) {
        cancelLevelsLocked();
        return;
    }
    if (!request.id) {
        request = (LevelRequest){++nextStroke, gesture.action, 0, c->frameTime};
        // Read the base level when both fingers have landed. Nothing is
        // written until they pass the direction and distance thresholds.
        signalLevelsLocked();
    }
    if (gesture.phase == Adjusting)
        c->adjusting = gesture.action;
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
    return fmin(high, fmax(low, previous + steps * (action == AdjustVolume ? .018 : .026)));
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
                    if (session.status == LevelOK) {
                        double value = adjustedLevel(r.action, session.device.initial, session.value, delta);
                        if (fabs(value - session.value) > .0001) {
                            session.status = changeDevice(&session.device, value);
                            if (session.status == LevelOK)
                                session.value = value;
                        }
                        session.nextWrite =
                            now() + (session.device.backend == ExternalBrightness ? .042 : .020);
                    }
                    LevelStatus status = session.status;
                    double shown = session.value;
                    session.reported = status != LevelOK;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (levelFeedback && now() - r.changed < .45)
                            levelFeedback(r.action, status, shown);
                    });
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
