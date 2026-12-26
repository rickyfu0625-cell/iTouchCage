#import <IOKit/hidsystem/IOLLEvent.h>
#import <IOKit/hidsystem/ev_keymap.h>

// The app never observes keyboard input. Only these four non-repeating media
// actions can be requested, by an already recognised physical edge gesture.
static NSEvent *mediaEvent(EdgeAction action, BOOL increase, BOOL down) {
    int key;
    if (action == AdjustVolume)
        key = increase ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN;
    else if (action == AdjustBrightness)
        key = increase ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN;
    else
        return nil;
    NSInteger flags = (down ? NX_KEYDOWN : NX_KEYUP) << 8;
    return [NSEvent otherEventWithType:NSEventTypeSystemDefined
                              location:NSZeroPoint
                         modifierFlags:(NSEventModifierFlags)flags
                             timestamp:now()
                          windowNumber:0
                               context:nil
                               subtype:NX_SUBTYPE_AUX_CONTROL_BUTTONS
                                 data1:(key << 16) | flags
                                 data2:-1];
}
static BOOL sameDisplay(const LevelDevice *d) {
    return d->display && CGMainDisplayID() == d->display && CGDisplayIsActive(d->display) &&
           !CGDisplayIsAsleep(d->display);
}
static BOOL sendMediaStep(LevelDevice *d, BOOL increase) {
    BOOL audio = d->backend == SystemVolume;
    if (!audio) {
        // Media keys can target a different panel when more than one is online.
        CGDirectDisplayID online[2];
        uint32_t count = 0;
        if (!CGDisplayIsBuiltin(d->display) || CGGetOnlineDisplayList(2, online, &count) != kCGErrorSuccess ||
            count != 1 || online[0] != d->display)
            return NO;
    }
    if (!CGPreflightPostEventAccess())
        return NO;
    EdgeAction a = audio ? AdjustVolume : AdjustBrightness;
    __attribute__((objc_precise_lifetime)) NSEvent *down = mediaEvent(a, increase, YES);
    __attribute__((objc_precise_lifetime)) NSEvent *up = mediaEvent(a, increase, NO);
    CGEventRef press = down.CGEvent, release = up.CGEvent;
    if (!press || !release || !stillLive(d))
        return NO;
    // Do not combine with shortcuts for Settings, mirroring or fine adjustment.
    if (CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) &
        (kCGEventFlagMaskControl | kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand |
         kCGEventFlagMaskShift))
        return NO;
    // Preserve local trackpad and mouse events between adjacent steps.
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState);
    if (!source)
        return NO;
    CGEventSourceSetLocalEventsSuppressionInterval(source, 0);
    CGEventSetSource(press, source);
    CGEventSetSource(release, source);
    CFRelease(source);
    if (audio ? checkAudio(d->output) != LevelOK : !sameDisplay(d))
        return NO;
    if (!stillLive(d))
        return NO;
    CGEventPost(kCGHIDEventTap, press);
    CGEventPost(kCGHIDEventTap, release);
    return YES;
}
static BOOL readScalar(LevelDevice *d, double *out) {
    Float32 scalar = 0;
    UInt32 size = sizeof scalar;
    if (AudioObjectGetPropertyData(d->output, &d->address, 0, NULL, &size, &scalar) ||
        size != sizeof scalar || !unitLevel(scalar))
        return NO;
    *out = scalar;
    return YES;
}
static LevelStatus readSystemLevel(LevelDevice *d, double *value) {
    if (d->backend == SystemVolume) {
        LevelStatus result = checkAudio(d->output);
        if (result == OutputMuted)
            *value = 0;
        if (result != LevelOK)
            return result;
        return readScalar(d, value) ? LevelOK : LevelFailed;
    }
    if (!sameDisplay(d))
        return OutputChanged;
    float v = 0;
    if (!displayAPI.get || displayAPI.get(d->display, &v) || !unitLevel(v))
        return LevelFailed;
    *value = v;
    return LevelOK;
}
static BOOL writeScalar(LevelDevice *d, double value) {
    Float32 scalar = (Float32)value;
    return unitLevel(value) && d->output == audioOutput() && stillLive(d) &&
           !AudioObjectSetPropertyData(d->output, &d->address, 0, NULL, sizeof scalar, &scalar);
}
static BOOL readQuietVolume(LevelDevice *d, double *volume) {
    return readScalar(d, volume) && *volume > .0001 && *volume <= .06;
}
// Do not toggle mute blindly or use a media key that might restore a high
// pre-mute level. Confirm a quiet level on the original device before unmuting.
static LevelStatus raiseFromMute(LevelDevice *d) {
    AudioObjectPropertyAddress mute = muteAddress();
    Boolean writable = false;
    if (!AudioObjectHasProperty(d->output, &mute) ||
        AudioObjectIsPropertySettable(d->output, &mute, &writable) || !writable)
        return NotSupported;
    LevelStatus before = checkAudio(d->output);
    if (before != OutputMuted)
        return before == LevelOK ? OutputChanged : before;
    if (!writeScalar(d, .05))
        return LevelFailed;
    double quiet = 0;
    for (int i = 0; i < 10; i++) {
        if (!stillLive(d) || d->output != audioOutput())
            return OutputChanged;
        if (readQuietVolume(d, &quiet))
            break;
        if (i == 9)
            return LevelFailed;
        usleep(4000);
    }
    LevelStatus s = checkAudio(d->output);
    // Some drivers already clear the mute flag on an absolute volume change.
    if (s == OutputMuted) {
        UInt32 off = 0;
        // Recheck immediately before releasing mute. The user or a driver
        // may have restored the old loud level during the property queries.
        if (!readQuietVolume(d, &quiet))
            return LevelChanged;
        if (d->output != audioOutput() || !stillLive(d))
            return OutputChanged;
        if (AudioObjectSetPropertyData(d->output, &mute, 0, NULL, sizeof off, &off))
            return LevelFailed;
        for (int i = 0; i < 10 && (s = checkAudio(d->output)) == OutputMuted; i++) {
            if (!stillLive(d))
                return OutputChanged;
            usleep(4000);
        }
    }
    if (s != LevelOK)
        return s;
    if (!stillLive(d) || d->output != audioOutput())
        return OutputChanged;
    if (!readQuietVolume(d, &quiet))
        return LevelChanged;
    d->muted = NO;
    d->applied = quiet;
    return LevelOK;
}
// A driver may acknowledge a write without changing the value (fixed outputs,
// clamps, or a concurrent device change). Only report a measured change.
static LevelStatus confirmDirectStep(LevelDevice *d, double start, BOOL up) {
    for (int i = 0; i < 12; i++) {
        if (!stillLive(d))
            return OutputChanged;
        double observed = start;
        LevelStatus state = readSystemLevel(d, &observed);
        if (state == OutputMuted && d->backend == SystemVolume && !up) {
            d->muted = YES;
            d->applied = 0;
            return LevelOK;
        }
        if (state != LevelOK)
            return state;
        if ((observed - start) * (up ? 1 : -1) > .0001) {
            d->applied = observed;
            return LevelOK;
        }
        usleep(4000);
    }
    d->applied = start;
    return LevelFailed;
}
static BOOL (*postSystemStep)(LevelDevice *, BOOL) = sendMediaStep;
// A level may change independently between frames or during media key setup.
// Allow tiny round-off only if the step still moves the requested way.
static LevelStatus checkStepStart(LevelDevice *d, double value, double *start) {
    LevelStatus state = readSystemLevel(d, start);
    if (state != LevelOK)
        return state;
    if (fabs(*start - d->previous) > .005 || (value - *start) * (value - d->previous) <= 0)
        return LevelChanged;
    return LevelOK;
}
static LevelStatus changeSystemLevel(LevelDevice *d, double value) {
    const BOOL audio = d->backend == SystemVolume, up = value > d->previous;
    d->systemHUD = NO;
    if (audio && d->muted)
        return up ? raiseFromMute(d) : OutputMuted;
    double start = 0;
    LevelStatus state = checkStepStart(d, value, &start);
    if (state != LevelOK)
        return state;
    // A global media key is appropriate only for a full step. Guard rails,
    // unsupported shortcuts and external displays use the absolute backend.
    BOOL tryMedia = !d->directOnly && fabs(value - start) >= 1. / 16. && (audio || up || start > .095);
    if (tryMedia && postSystemStep(d, up)) {
        d->systemHUD = YES;
        // A posted key is not proof of a change. Confirm the direction before
        // feedback. Never also write the same step if delivery is delayed.
        for (int i = 0; i < 17; i++) {
            usleep(5000);
            if (!stillLive(d))
                return OutputChanged;
            double observed = 0;
            LevelStatus s = readSystemLevel(d, &observed);
            if (s == OutputMuted && audio && !up) {
                d->muted = YES;
                d->applied = 0;
                return LevelOK;
            }
            if (s != LevelOK)
                return s;
            if ((observed - start) * (up ? 1 : -1) > .0001) {
                d->applied = observed;
                return LevelOK;
            }
        }
        d->directOnly = YES;
        d->applied = start;
        return LevelOK;
    }
    if (!stillLive(d))
        return OutputChanged;
    if (tryMedia) {
        // A failed key attempt may have waited on the system. Do not fall
        // back to an absolute write using a value sampled before that wait.
        state = checkStepStart(d, value, &start);
        if (state != LevelOK)
            return state;
    }
    if (audio) {
        if (!tryMedia && (state = checkAudio(d->output)) != LevelOK)
            return state;
        if (!writeScalar(d, value))
            return LevelFailed;
        return confirmDirectStep(d, start, up);
    }
    if (!sameDisplay(d))
        return OutputChanged;
    if (!displayAPI.set || !stillLive(d) || displayAPI.set(d->display, (float)value))
        return LevelFailed;
    return confirmDirectStep(d, start, up);
}
