#import <AudioToolbox/AudioHardwareService.h>
#import <CoreAudio/CoreAudio.h>
#import <unistd.h>

// All device access happens on one serial queue. Bind a gesture to the output
// it started on so a hot plug cannot redirect an in-flight adjustment.
typedef NS_ENUM(int, LevelStatus) {
    LevelOK,
    NotSupported,
    OutputChanged,
    OutputMuted,
    LevelFailed,
    LevelChanged,
    LevelMinimum,
    LevelMaximum,
    StrokeLimit
};
static BOOL isLevelLimit(LevelStatus status) {
    return status == LevelMinimum || status == LevelMaximum || status == StrokeLimit;
}
typedef NS_ENUM(int, LevelBackend) { NoControl, SystemVolume, AppleBrightness, ExternalBrightness };
typedef struct {
    LevelBackend backend;
    double initial;
    AudioDeviceID output;
    AudioObjectPropertyAddress address;
    CGDirectDisplayID display;
    uint64_t bus;
    CFTypeRef channel;
    uint16_t maximum;
    double luminanceReadAt;
    BOOL muted, systemHUD, directOnly;
    double previous, applied;
    uint64_t stroke;
} LevelDevice;

// Invalidated immediately on lift, disable, output cancellation or disconnect.
// Do not hold the touch lock across any hardware call or wait.
static _Atomic(uint64_t) liveStroke;
static BOOL stillLive(const LevelDevice *d) { return d->stroke && d->stroke == liveStroke; }
static AudioObjectPropertyAddress muteAddress(void) {
    return (AudioObjectPropertyAddress){kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput,
                                        kAudioObjectPropertyElementMain};
}

static BOOL unitLevel(double value) { return isfinite(value) && value >= 0 && value <= 1; }
static AudioDeviceID audioOutput(void) {
    AudioObjectPropertyAddress key = {kAudioHardwarePropertyDefaultOutputDevice,
                                      kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioDeviceID result = kAudioObjectUnknown;
    UInt32 n = sizeof(result);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &key, 0, NULL, &n, &result) ||
        n != sizeof(result))
        return kAudioObjectUnknown;
    return result;
}
static LevelStatus checkAudio(AudioDeviceID output) {
    if (!output || output != audioOutput())
        return OutputChanged;
    AudioObjectPropertyAddress mute = muteAddress();
    if (AudioObjectHasProperty(output, &mute)) {
        UInt32 value = 0, n = sizeof(value);
        if (AudioObjectGetPropertyData(output, &mute, 0, NULL, &n, &value) || n != sizeof(value))
            return LevelFailed;
        if (value)
            return OutputMuted;
    }
    return LevelOK;
}
static LevelStatus openVolume(LevelDevice *d) {
    d->output = audioOutput();
    if (!d->output)
        return NotSupported;
    LevelStatus status = checkAudio(d->output);
    if (status != LevelOK && status != OutputMuted)
        return status;
    d->muted = status == OutputMuted;
    AudioObjectPropertySelector properties[] = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                kAudioDevicePropertyVolumeScalar};
    for (unsigned i = 0; i < sizeof(properties) / sizeof(*properties); i++) {
        d->address = (AudioObjectPropertyAddress){properties[i], kAudioDevicePropertyScopeOutput,
                                                  kAudioObjectPropertyElementMain};
        Boolean writable = false;
        if (!AudioObjectHasProperty(d->output, &d->address) ||
            AudioObjectIsPropertySettable(d->output, &d->address, &writable) || !writable)
            continue;
        Float32 vol = 0;
        UInt32 n = sizeof(vol);
        if (!AudioObjectGetPropertyData(d->output, &d->address, 0, NULL, &n, &vol) && n == sizeof(vol) &&
            unitLevel(vol)) {
            // The old pre-mute level can be loud. Do not base an upward stroke on it.
            d->initial = d->muted ? 0 : vol;
            d->backend = SystemVolume;
            return LevelOK;
        }
    }
    return NotSupported;
}

typedef CFTypeRef (*CreateAV)(CFAllocatorRef, io_service_t);
typedef IOReturn (*ExchangeAV)(CFTypeRef, uint32_t, uint32_t, void *, uint32_t);
static struct {
    int (*get)(CGDirectDisplayID, float *);
    int (*set)(CGDirectDisplayID, float);
    int (*can)(CGDirectDisplayID);
    CreateAV open;
    ExchangeAV send, read;
} displayAPI;
static void loadDisplayAPI(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                          RTLD_LAZY | RTLD_LOCAL);
        if (ds) {
            displayAPI.get = dlsym(ds, "DisplayServicesGetBrightness");
            displayAPI.set = dlsym(ds, "DisplayServicesSetBrightness");
            displayAPI.can = dlsym(ds, "DisplayServicesCanChangeBrightness");
        }
        displayAPI.open = dlsym(RTLD_DEFAULT, "IOAVServiceCreateWithService");
        displayAPI.send = dlsym(RTLD_DEFAULT, "IOAVServiceWriteI2C");
        displayAPI.read = dlsym(RTLD_DEFAULT, "IOAVServiceReadI2C");
    });
}
// Query and update only the standard monitor luminance field, VCP 0x10.
static uint8_t packetXor(uint8_t initial, const uint8_t *data, size_t n) {
    for (size_t i = 0; i < n; i++)
        initial ^= data[i];
    return initial;
}
static BOOL readLuminancePacket(LevelDevice *d, const uint8_t *reply, size_t size) {
    if (!reply || size != 11 || reply[0] != 0x6e || reply[1] != 0x88 || reply[2] != 0x02 || reply[3] != 0 ||
        reply[4] != 0x10 || reply[5] != 0 || packetXor(0x50, reply, size) != 0)
        return NO;
    uint16_t maximum = reply[6] * 256 + reply[7], value = reply[8] * 256 + reply[9];
    if (!maximum || value > maximum)
        return NO;
    d->initial = (double)value / maximum;
    d->maximum = maximum;
    return YES;
}
static BOOL getLuminance(LevelDevice *d) {
    for (int variant = 0; variant < 2; variant++) {
        if (!stillLive(d))
            return NO;
        uint8_t request[] = {0x82, 0x01, 0x10, 0}, reply[11] = {0};
        request[3] = packetXor(variant ? 0x6e : 0x6e ^ 0x51, request, 3);
        if (displayAPI.send(d->channel, 0x37, 0x51, request, sizeof(request)))
            continue;
        usleep(65000);
        if (!stillLive(d))
            return NO;
        if (!displayAPI.read(d->channel, 0x37, 0, reply, sizeof(reply)) &&
            readLuminancePacket(d, reply, sizeof(reply))) {
            d->luminanceReadAt = now();
            return YES;
        }
    }
    return NO;
}
static BOOL setLuminance(LevelDevice *d, double level) {
    if (!unitLevel(level) || !d->maximum || !d->channel || !displayAPI.send)
        return NO;
    uint16_t value = (uint16_t)lround(level * d->maximum);
    uint8_t packet[] = {0x84, 0x03, 0x10, (uint8_t)(value >> 8), (uint8_t)value, 0};
    packet[5] = packetXor(0x6e ^ 0x51, packet, 5);
    return displayAPI.send(d->channel, 0x37, 0x51, packet, sizeof(packet)) == kIOReturnSuccess;
}
static io_service_t externalBus(void) {
    // Avoid guessing which monitor to change if several are attached.
    CGDirectDisplayID list[16];
    uint32_t count = 0, external = 0;
    if (CGGetOnlineDisplayList(16, list, &count) != kCGErrorSuccess || count >= 16)
        return IO_OBJECT_NULL;
    for (unsigned i = 0; i < count; i++)
        if (!CGDisplayIsBuiltin(list[i]))
            external++;
    if (external != 1)
        return IO_OBJECT_NULL;
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) !=
        KERN_SUCCESS)
        return IO_OBJECT_NULL;
    io_service_t item, found = IO_OBJECT_NULL;
    while ((item = IOIteratorNext(iter))) {
        if ([deviceProperty(item, CFSTR("Location")) isEqual:@"External"]) {
            if (found) {
                IOObjectRelease(item);
                IOObjectRelease(found);
                found = IO_OBJECT_NULL;
                break;
            }
            found = item;
        } else
            IOObjectRelease(item);
    }
    IOObjectRelease(iter);
    return found;
}
static LevelStatus openBrightness(LevelDevice *d) {
    loadDisplayAPI();
    d->display = CGMainDisplayID();
    if (!d->display || !CGDisplayIsActive(d->display) || CGDisplayIsAsleep(d->display))
        return NotSupported;
    float value = -1;
    if (displayAPI.get && displayAPI.set && (!displayAPI.can || displayAPI.can(d->display)) &&
        !displayAPI.get(d->display, &value) && unitLevel(value)) {
        d->backend = AppleBrightness;
        d->initial = value;
        return LevelOK;
    }
    if (CGDisplayIsBuiltin(d->display) || !displayAPI.open || !displayAPI.send || !displayAPI.read)
        return NotSupported;
    io_service_t s = externalBus();
    if (!s)
        return NotSupported;
    if (IORegistryEntryGetRegistryEntryID(s, &d->bus) == KERN_SUCCESS && d->bus)
        d->channel = displayAPI.open(NULL, s);
    IOObjectRelease(s);
    if (!d->channel || !getLuminance(d))
        return NotSupported;
    d->backend = ExternalBrightness;
    return LevelOK;
}
static void closeLevel(LevelDevice *d) {
    if (d->channel)
        CFRelease(d->channel);
    *d = (LevelDevice){0};
}
static LevelStatus openLevel(LevelDevice *d, EdgeAction action) {
    uint64_t stroke = d->stroke;
    closeLevel(d);
    d->stroke = stroke;
    if (action == AdjustBrightness)
        return openBrightness(d);
    if (action == AdjustVolume)
        return openVolume(d);
    return NotSupported;
}
#include "SystemLevels.h"
// DDC displays expose integer notches. Use the same rounding for deciding
// whether a step is possible as for sending it to the monitor.
static double deviceLevel(const LevelDevice *d, double value) {
    return d->backend == ExternalBrightness && d->maximum ? round(value * d->maximum) / d->maximum : value;
}
static BOOL sameExternalDisplay(const LevelDevice *d) {
    if (!sameDisplay(d))
        return NO;
    io_service_t s = externalBus();
    uint64_t id = 0;
    BOOL same = s && IORegistryEntryGetRegistryEntryID(s, &id) == KERN_SUCCESS && id == d->bus;
    if (s)
        IOObjectRelease(s);
    return same && sameDisplay(d);
}
// A blocked step must never send a media key or request a volume/brightness
// write. Verify that the last measured endpoint still belongs to this output.
static LevelStatus confirmLimit(LevelDevice *d, double expected, double movement) {
    double actual = 0;
    if (d->backend == ExternalBrightness) {
        if (!sameExternalDisplay(d))
            return OutputChanged;
        // Opening the monitor may already have sampled this very movement.
        if (d->luminanceReadAt >= movement && d->initial == expected)
            return LevelOK;
        LevelDevice sample = *d; // Preserve the starting level and the stroke limits.
        if (!getLuminance(&sample) || sample.maximum != d->maximum)
            return LevelFailed;
        if (!sameDisplay(d))
            return OutputChanged;
        actual = sample.initial;
    } else if (d->backend == SystemVolume || d->backend == AppleBrightness) {
        LevelStatus status = readSystemLevel(d, &actual);
        if (status == OutputMuted && expected <= .0001) {
            // Some outputs publish mute one frame after the scalar reaches zero.
            d->muted = YES;
            return LevelOK;
        }
        if (status != LevelOK)
            return status;
        if (d->muted)
            return LevelChanged;
    } else {
        return NotSupported;
    }
    return fabs(actual - expected) <= .0001 ? LevelOK : LevelChanged;
}
static LevelStatus writeLevel(LevelDevice *d, double value) {
    if (!unitLevel(value) || !stillLive(d))
        return LevelFailed;
    if (d->backend == SystemVolume || d->backend == AppleBrightness)
        return changeSystemLevel(d, value);
    if (d->backend == ExternalBrightness) {
        if (!sameExternalDisplay(d))
            return OutputChanged;
        if (!d->maximum)
            return LevelFailed;
        d->applied = deviceLevel(d, value);
        if (fabs(d->applied - d->previous) < .0001)
            return LevelOK;
        return stillLive(d) && setLuminance(d, d->applied) ? LevelOK : LevelFailed;
    }
    return NotSupported;
}
