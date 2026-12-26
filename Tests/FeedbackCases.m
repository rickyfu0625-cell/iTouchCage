#include "OutputFixtures.h"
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
    d = startVolume(YES);
    restoreAfterQuietRead = YES;
    assert(stepTo(&d, .05) == LevelChanged && !muteWrites && muted && volume == .9f);
    d = startVolume(YES);
    restoreOnUnmute = YES;
    assert(stepTo(&d, .05) == LevelChanged && muteWrites == 1 && volume == .9f);
    d = startVolume(NO);
    liftDuringOutputRead = YES;
    assert(!writeScalar(&d, .5) && !volumeWrites);
}
static BOOL interruptedMediaStep(LevelDevice *d, BOOL up) {
    assert(!up);
    // System settings changed while checking whether a media key can be sent.
    volume = luminance = .05f;
    return NO;
}
static void competingChanges(void) {
    // An old target of 68.75% must never replace a new 5% volume on a DOWN stroke.
    for (int direct = 0; direct < 2; direct++) {
        for (int sign = -1; sign <= 1; sign += 2) {
            LevelDevice d = startVolume(NO);
            d.directOnly = direct;
            volume = .05;
            assert(stepTo(&d, d.previous + sign / 16.) == LevelChanged);
            assert(!packets && !volumeWrites && volume == .05f);
            d = (LevelDevice){.backend = AppleBrightness,
                              .display = screen,
                              .previous = .75,
                              .stroke = liveStroke,
                              .directOnly = direct};
            luminance = .1;
            assert(stepTo(&d, d.previous + sign / 16.) == LevelChanged);
            assert(!packets && !displayWrites && luminance == .1f);
        }
    }
    LevelDevice d = startVolume(NO);
    // Even tiny differences cannot reverse a fractional step at the cap.
    volume = .753;
    assert(stepTo(&d, .751) == LevelChanged && !volumeWrites && !packets);
    d = startVolume(NO);
    assert(stepTo(&d, .81) == LevelOK && volumeWrites == 1 && !packets);
    assert(levelMessage(AdjustVolume, LevelChanged).length);
    postSystemStep = interruptedMediaStep;
    d = startVolume(NO);
    assert(stepTo(&d, .6875) == LevelChanged && volume == .05f && !volumeWrites && !packets);
    resetLevels();
    d = (LevelDevice){.backend = AppleBrightness, .display = screen, .previous = luminance, .stroke = 57};
    assert(stepTo(&d, .4375) == LevelChanged && luminance == .05f && !displayWrites && !packets);
    postSystemStep = sendMediaStep;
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
static int indicatorCount;
static NSInteger lastImage;
static uint32_t levelCount;
@interface TestIndicator : NSObject <ITCLevelIndicator>
@end
@implementation TestIndicator
+ (id<ITCLevelIndicator>)sharedManager {
    return [self new];
}
- (void)showImage:(NSInteger)image
       onDisplayID:(CGDirectDisplayID)d
          priority:(uint32_t)priority
     msecUntilFade:(uint32_t)ms
    filledChiclets:(uint32_t)amount
     totalChiclets:(uint32_t)total
            locked:(bool)locked {
    assert(d == 77 && total == 64 && amount <= total && !locked);
    lastImage = image;
    levelCount = amount;
    indicatorCount++;
}
@end
static BOOL fakeIndicator(EdgeAction a, double v) {
    return showSystemIndicator(TestIndicator.sharedManager, 77, a, v);
}
static void indicatorCases(void) {
    assert(!showSystemIndicator(nil, 77, AdjustVolume, .2));
    assert(!showSystemIndicator(TestIndicator.sharedManager, 0, AdjustVolume, .2));
    assert(!fakeIndicator(ProtectOnly, .5) && !fakeIndicator(AdjustBrightness, NAN));
    assert(!indicatorCount && fakeIndicator(AdjustBrightness, .5));
    assert(lastImage == 1 && levelCount == 32);
    assert(fakeIndicator(AdjustVolume, 0) && lastImage == 4 && !levelCount);
    assert(fakeIndicator(AdjustVolume, .75) && lastImage == 3 && levelCount == 48);
    assert(indicatorCount == 3);
}
static void fakePulse(void) { pulses++; }
@interface App (PulseCases)
- (void)testPulses;
@end
@implementation App (PulseCases)
- (void)testPulses {
    filtering = YES;
    performPulse = fakePulse;
    directIndicator = fakeIndicator;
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
        r.single = YES;
        r.id += 100;
        r.changed = now();
        [self feedback:r status:LevelOK value:.25 native:NO changed:YES];
        assert(!levelPanel && lastImage == 3 && levelCount == 16 && indicatorCount == 4 + k &&
               pulses == k + 1);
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
        competingChanges();
        mediaCases();
        indicatorCases();
        [[App new] testPulses];
        puts("PASS quiet unmute, output changes, native key pairs and readback, fallback, pulse gating. No "
             "real keys, volume, brightness or haptics.");
    }
    return 0;
}
