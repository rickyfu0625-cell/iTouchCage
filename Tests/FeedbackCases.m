// No output changes, global key injection or haptics. Exercise the production
// CoreAudio, media-key and display paths using only local, observable doubles.
#import <Cocoa/Cocoa.h>
#import <AudioToolbox/AudioHardwareService.h>
#import <CoreAudio/CoreAudio.h>
#import <IOKit/hidsystem/ev_keymap.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#import <assert.h>

static AudioDeviceID output;
static UInt32 muted;
static Float32 volume, luminance;
static int volumeWrites, muteWrites, displayWrites, packets, lastKey, pulses;
static BOOL writable, autoUnmute, refuse, stale, swapped, readFailure, failMute, delayed, allowKeys;
static BOOL changeOnMute, invalidate, builtin, asleep;
static uint32_t online;
static CGDirectDisplayID screen;
static CGEventFlags held;
static void resetLevels(void) {
    volumeWrites = muteWrites = displayWrites = packets = 0;
    lastKey = -1;
    output = 1001;
    volume = .75;
    luminance = .5;
    muted = 0;
    writable = allowKeys = builtin = YES;
    screen = 71;
    online = 1;
    autoUnmute = refuse = stale = swapped = readFailure = failMute = delayed = NO;
    changeOnMute = invalidate = asleep = NO;
    held = 0;
}
static OSStatus getProperty(AudioObjectID o, const AudioObjectPropertyAddress *p, UInt32 n, const void *q,
                            UInt32 *size, void *out) {
    assert(n == 0 && !q && *size == 4);
    if (p->mSelector == kAudioHardwarePropertyDefaultOutputDevice) {
        assert(o == kAudioObjectSystemObject);
        *(AudioDeviceID *)out = output;
    } else if (p->mSelector == kAudioDevicePropertyMute) {
        assert(o == 1001);
        *(UInt32 *)out = muted;
    } else {
        assert(o == 1001);
        if (readFailure)
            return -1;
        *(Float32 *)out = volume;
    }
    return noErr;
}
static OSStatus setProperty(AudioObjectID o, const AudioObjectPropertyAddress *p, UInt32 n, const void *q,
                            UInt32 size, const void *data);
static OSStatus settable(AudioObjectID o, const AudioObjectPropertyAddress *p, Boolean *value) {
    *value = writable || p->mSelector != kAudioDevicePropertyMute;
    return noErr;
}
static Boolean has(AudioObjectID o, const AudioObjectPropertyAddress *p) { return o == 1001; }
static int getDisplay(CGDirectDisplayID d, float *value) {
    assert(d == screen && !asleep);
    *value = luminance;
    return 0;
}
static int putDisplay(CGDirectDisplayID d, float value) {
    assert(d == screen && !asleep && value >= 0 && value <= 1);
    displayWrites++;
    if (!stale)
        luminance = value;
    return refuse ? -1 : 0;
}
static CGError displayList(uint32_t cap, CGDirectDisplayID *list, uint32_t *count) {
    if (cap > 0)
        list[0] = screen;
    if (cap > 1)
        list[1] = screen + 1;
    *count = online;
    return kCGErrorSuccess;
}
static void captureKey(CGEventTapLocation location, CGEventRef event) {
    assert(location == kCGHIDEventTap && allowKeys);
    NSEvent *e = [NSEvent eventWithCGEvent:event];
    assert(e && e.type == NSEventTypeSystemDefined && e.subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS);
    int key = (int)(e.data1 >> 16), flags = (int)(e.data1 & 0xffff);
    assert(flags == ((packets % 2 ? NX_KEYUP : NX_KEYDOWN) << 8));
    assert(!(packets % 2) || key == lastKey);
    lastKey = key;
    packets++;
    if (flags != (NX_KEYDOWN << 8) || delayed)
        return;
    switch (key) {
    case NX_KEYTYPE_SOUND_UP:
        volume = fminf(1, volume + 1.f / 16);
        break;
    case NX_KEYTYPE_SOUND_DOWN:
        volume = fmaxf(0, volume - 1.f / 16);
        muted = volume == 0;
        break;
    case NX_KEYTYPE_BRIGHTNESS_UP:
        luminance = fminf(1, luminance + 1.f / 16);
        break;
    case NX_KEYTYPE_BRIGHTNESS_DOWN:
        luminance = fmaxf(0, luminance - 1.f / 16);
        break;
    default:
        assert(0);
    }
}
#define AudioObjectGetPropertyData getProperty
#define AudioObjectSetPropertyData setProperty
#define AudioObjectIsPropertySettable settable
#define AudioObjectHasProperty has
#define CGEventPost captureKey
#define CGMainDisplayID() screen
#define CGDisplayIsActive(d) ((d) == screen)
#define CGDisplayIsBuiltin(d) (builtin && (d) == screen)
#define CGDisplayIsAsleep(d) (asleep || (d) != screen)
#define CGGetOnlineDisplayList displayList
#define CGPreflightPostEventAccess() allowKeys
#define CGEventSourceFlagsState(which) held
#define main dormantMain
#include "Guard.m"
#undef main

static OSStatus setProperty(AudioObjectID o, const AudioObjectPropertyAddress *p, UInt32 n, const void *q,
                            UInt32 size, const void *data) {
    assert(o == 1001 && o == output && !n && !q && size == 4);
    if (p->mSelector == kAudioDevicePropertyMute) {
        assert(writable && *(UInt32 *)data == 0 && muted && volume <= .06 && volume > 0);
        muteWrites++;
        if (failMute)
            return -1;
        muted = 0;
        if (changeOnMute)
            output = 1002;
    } else {
        Float32 v = *(Float32 *)data;
        assert(unitLevel(v));
        if (muted)
            assert(fabs(v - .05) < .00001);
        volumeWrites++;
        if (refuse)
            return -1;
        if (!stale)
            volume = v;
        if (autoUnmute)
            muted = 0;
        if (swapped)
            output = 1002;
        if (invalidate)
            liveStroke = 0;
    }
    return noErr;
}
static LevelDevice startVolume(BOOL silent) {
    resetLevels();
    muted = silent;
    LevelDevice d = {0};
    assert(openLevel(&d, AdjustVolume) == LevelOK && d.backend == SystemVolume);
    assert(d.initial == (silent ? 0 : .75) && d.muted == silent);
    d.previous = d.initial;
    d.stroke = liveStroke = 57;
    return d;
}
static LevelStatus stepTo(LevelDevice *d, double next) {
    d->applied = next;
    return writeLevel(d, next);
}
static void mutedCases(void) {
    for (int i = 0; i < 10; i++) {
        LevelDevice d = startVolume(YES);
        switch (i) {
        case 1:
            autoUnmute = YES;
            break;
        case 2:
            writable = NO;
            break;
        case 3:
            stale = YES;
            break;
        case 4:
            swapped = YES;
            break;
        case 5:
            refuse = YES;
            break;
        case 6:
            failMute = YES;
            break;
        case 7:
            changeOnMute = YES;
            break;
        case 8:
            invalidate = YES;
            break;
        case 9:
            readFailure = YES;
            break;
        }
        assert(stepTo(&d, 0) == OutputMuted && !volumeWrites && !muteWrites);
        LevelStatus result = stepTo(&d, .05);
        if (i <= 1) {
            assert(result == LevelOK && !d.muted && !muted && fabs(volume - .05) < .00001);
            assert(fabs(d.applied - .05) < .00001 && volumeWrites == 1 && muteWrites == !autoUnmute);
        } else {
            assert(result != LevelOK && (muted || changeOnMute));
            if (!writable)
                assert(!volumeWrites);
            if (!changeOnMute && !failMute)
                assert(!muteWrites);
        }
        assert(!packets && !d.systemHUD);
    }
    LevelDevice d = startVolume(YES);
    output = 1002;
    assert(stepTo(&d, .05) == OutputChanged && !volumeWrites && !muteWrites);
    d = startVolume(YES);
    muted = 0;
    assert(stepTo(&d, .05) == OutputChanged && !volumeWrites);
}
static void mediaCases(void) {
    assert(!mediaEvent(ProtectOnly, YES, YES));
    for (int sign = -1; sign <= 1; sign += 2) {
        LevelDevice d = startVolume(NO);
        double next = d.previous + sign / 16.;
        assert(stepTo(&d, next) == LevelOK && d.systemHUD && d.applied == next);
        assert(packets == 2 && lastKey == (sign > 0 ? NX_KEYTYPE_SOUND_UP : NX_KEYTYPE_SOUND_DOWN));
        assert(!volumeWrites && !muteWrites && volume == next);
        resetLevels();
        d = (LevelDevice){.backend = AppleBrightness, .display = screen, .previous = luminance, .stroke = 57};
        next = d.previous + sign / 16.;
        assert(stepTo(&d, next) == LevelOK && d.systemHUD && d.applied == next);
        assert(packets == 2 && lastKey == (sign > 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN));
        assert(!displayWrites && luminance == next);
    }
    LevelDevice d = startVolume(NO);
    delayed = YES;
    assert(stepTo(&d, .8125) == LevelOK && d.directOnly && d.applied == .75);
    assert(!volumeWrites && packets == 2);
    assert(stepTo(&d, .8125) == LevelOK && !d.systemHUD && volumeWrites == 1 && packets == 2);
    d = startVolume(NO);
    allowKeys = NO;
    assert(stepTo(&d, .8125) == LevelOK && !d.systemHUD && volumeWrites == 1 && !packets);
    d = startVolume(NO);
    allowKeys = NO;
    stale = YES;
    assert(stepTo(&d, .8125) == LevelFailed && d.applied == .75 && !packets);
    d = startVolume(NO);
    held = kCGEventFlagMaskAlternate;
    assert(stepTo(&d, .6875) == LevelOK && !d.systemHUD && !packets && volumeWrites == 1);
    d = startVolume(NO);
    output = 1002;
    assert(stepTo(&d, .8125) == OutputChanged && !packets && !volumeWrites);
    d = startVolume(NO);
    liveStroke = 0;
    assert(stepTo(&d, .6875) == LevelFailed && !packets && !volumeWrites);
    d = startVolume(NO);
    volume = d.previous = .0625;
    assert(stepTo(&d, 0) == LevelOK && d.muted && d.applied == 0 && packets == 2);
    d.previous = 0;
    assert(stepTo(&d, .05) == LevelOK && !d.muted && !muted && packets == 2 && !d.systemHUD);
    resetLevels();
    d = (LevelDevice){.backend = AppleBrightness, .display = screen, .previous = luminance, .stroke = 57};
    online = 2;
    assert(stepTo(&d, .5625) == LevelOK && !d.systemHUD && !packets && displayWrites == 1);
    online = 1;
    d.previous = luminance = .07;
    assert(stepTo(&d, .03) == LevelOK && !d.systemHUD && !packets && displayWrites == 2);
    asleep = YES;
    assert(stepTo(&d, .15) == OutputChanged && !packets && displayWrites == 2);
    screen++;
    assert(stepTo(&d, .15) == OutputChanged && !packets && displayWrites == 2);
}
static void fakePulse(void) { pulses++; }
@interface App (PulseCases)
- (void)testPulses;
@end
@implementation App (PulseCases)
- (void)testPulses {
    filtering = YES;
    performPulse = fakePulse;
    for (int k = 0; k < PadCount; k++) {
        PadState *p = &pads[k], *peer = &pads[1 - k];
        configs[k].layout.enabled = YES;
        p->device = p;
        p->canPulse = p->motion = p->enabled = YES;
        p->gesture.phase = Adjusting;
        p->contacts.adjusting = AdjustVolume;
        p->contacts.count = 1;
        LevelRequest r = {liveStroke = 100 + k, AdjustVolume, 1, now(), p, YES};
        request = r;
        [self feedback:r status:LevelOK value:.5 native:YES changed:YES];
        assert(!levelPanel && pulses == k + 1);
        [self feedback:r status:LevelOK value:.5 native:NO changed:NO];
        assert(!levelPanel);
        [self feedback:r status:LevelOK value:.5 native:YES changed:NO];
        assert(pulses == k + 1);
        assert(!shouldPulse(r, LevelFailed, YES, now()) && !shouldPulse(r, LevelOK, YES, r.changed + .3));
        peer->contacts.count = 1;
        peer->lastMovement = r.changed + .01;
        assert(!shouldPulse(r, LevelOK, YES, now()));
        peer->contacts.count = 0;
        p->canPulse = NO;
        assert(!shouldPulse(r, LevelOK, YES, now()));
        p->canPulse = YES;
        r.haptics = NO;
        assert(!shouldPulse(r, LevelOK, YES, now()));
        r.haptics = YES;
        p->gesture.phase = WaitForLift;
        assert(!shouldPulse(r, LevelOK, YES, now()));
        p->gesture.phase = Adjusting;
        liveStroke = 0;
        assert(!shouldPulse(r, LevelOK, YES, now()));
        p->device = NULL;
    }
    filtering = NO;
}
@end
int main(void) {
    @autoreleasepool {
        displayAPI.get = getDisplay;
        displayAPI.set = putDisplay;
        mutedCases();
        mediaCases();
        [[App new] testPulses];
        puts("PASS quiet unmute, output changes, native key pairs and readback, fallback, pulse gating. No "
             "real keys, volume, brightness or haptics.");
    }
    return 0;
}
