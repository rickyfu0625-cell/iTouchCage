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
static BOOL restoreAfterQuietRead, restoreOnUnmute, liftDuringOutputRead;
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
    restoreAfterQuietRead = restoreOnUnmute = liftDuringOutputRead = NO;
    held = 0;
}
static void cancelStroke(void);
static OSStatus getProperty(AudioObjectID o, const AudioObjectPropertyAddress *p, UInt32 n, const void *q,
                            UInt32 *size, void *out) {
    assert(n == 0 && !q && *size == 4);
    if (p->mSelector == kAudioHardwarePropertyDefaultOutputDevice) {
        assert(o == kAudioObjectSystemObject);
        *(AudioDeviceID *)out = output;
        if (liftDuringOutputRead)
            cancelStroke();
    } else if (p->mSelector == kAudioDevicePropertyMute) {
        assert(o == 1001);
        *(UInt32 *)out = muted;
    } else {
        assert(o == 1001);
        if (readFailure)
            return -1;
        *(Float32 *)out = volume;
        if (restoreAfterQuietRead && volumeWrites)
            volume = .9;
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
static void cancelStroke(void) { liveStroke = 0; }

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
        if (restoreOnUnmute)
            volume = .9;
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
