// Exercise AppKit on a single, off-screen settings window. No system-wide
// appearance setting, authorization, device, or login item is accessed.
#define main guardedMain
#include "Guard.m"
#undef main

static CGFloat brightness(NSBitmapImageRep *rep, int x, int y) {
    NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    assert(c && c.alphaComponent > .97);
    return .2126 * c.redComponent + .7152 * c.greenComponent + .0722 * c.blueComponent;
}
@interface App (InterfaceChecks)
- (void)exercise;
@end
@implementation App (InterfaceChecks)
- (void)exercise {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *sample = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self buildSettingsWithDefaults:sample];
    assert(win && [win.title containsString:@"iTouchCage"]);
    assert(![self applicationShouldTerminateAfterLastWindowClosed:NSApp] && !tap && !filtering);
    assert(margin.left == .15 && margin.right == .15 && margin.top == 0 && margin.bottom == 0);
    assert(motion.state == NSControlStateValueOn && menuMark().isTemplate);
    assert(sameLayout(edgeLayout, presetLayout(presets[0])));
    loaded = YES;
    ready = YES;
    wanted = YES;
    authorized = NO;
    [self render];
    assert(!grant.hidden && !locate.hidden);
    // Deliberately different widths exercise the top / bottom mapping.
    sliders[0].doubleValue = 15;
    sliders[1].doubleValue = 15;
    sliders[2].doubleValue = 10;
    sliders[3].doubleValue = 16;
    [self update:nil];
    assert(margin.left == .15 && margin.right == .15 && margin.top == .10 && margin.bottom == .16);
    assert(inBand(CGPointMake(.5, .91), margin) && !inBand(CGPointMake(.5, .89), margin));
    assert(inBand(CGPointMake(.5, .15), margin) && !inBand(CGPointMake(.5, .17), margin));
    authorized = YES;
    filtering = YES;
    includeMotion = YES;
    pad = (void *)0x121;
    Touch samplePoints[] = {{.ident = 1, .x = .45, .y = .55, .state = 4},
                            {.ident = 2, .x = .57, .y = .61, .state = 4},
                            {.ident = 3, .x = .93, .y = .07, .state = 4}};
    frame(pad, samplePoints, 3, 0, 0);
    [self render];
    assert(grant.hidden && locate.hidden && [status.stringValue containsString:@"中间双指"]);
    assert([run.title isEqualToString:@"暂停过滤"]);
    sliders[2].doubleValue = sliders[3].doubleValue = 0;
    [self update:nil];
    frame(pad, samplePoints, 2, 0, 0);
    [self render];
    NSView *surface = win.contentView;
    BOOL dark = YES;
    for (int i = 0; i < 6; i++, dark = !dark) {
        @autoreleasepool {
            NSApp.appearance =
                [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            [surface layoutSubtreeIfNeeded];
            [surface displayIfNeeded];
            __block NSBitmapImageRep *rep;
            [surface.effectiveAppearance performAsCurrentDrawingAppearance:^{
                rep = [surface bitmapImageRepForCachingDisplayInRect:surface.bounds];
                [surface cacheDisplayInRect:surface.bounds toBitmapImageRep:rep];
            }];
            CGFloat bg = brightness(rep, 10, rep.pixelsHigh / 2);
            CGFloat ink = bg;
            // Look at the actual heading glyphs, not just the label's dynamic color.
            int scale = (int)round(rep.pixelsWide / NSWidth(surface.bounds));
            for (int y = 31 * scale; y < 70 * scale; y++)
                for (int x = 100 * scale; x < 225 * scale; x++) {
                    CGFloat lum = brightness(rep, x, y);
                    ink = dark ? fmax(ink, lum) : fmin(ink, lum);
                }
            printf("appearance=%s background=%.3f heading=%.3f\n", dark ? "dark" : "light", bg, ink);
            fflush(stdout);
            const char *out = getenv("ITOUCHCAGE_PREVIEWS");
            if (out && i < 2) {
                NSString *name = dark ? @"settings-dark.png" : @"settings-light.png";
                NSString *dest = [[NSString stringWithUTF8String:out] stringByAppendingPathComponent:name];
                // An off-screen view can still inherit a monitor-specific ICC profile.
                NSBitmapImageRep *exportRep =
                    [rep bitmapImageRepByConvertingToColorSpace:NSColorSpace.sRGBColorSpace
                                                renderingIntent:NSColorRenderingIntentDefault];
                assert(exportRep);
                assert([[exportRep representationUsingType:NSBitmapImageFileTypePNG
                                                properties:@{}] writeToFile:dest atomically:YES]);
            }
            assert((dark && bg < .37 && ink > .72) || (!dark && bg > .74 && ink < .33));
        }
    }
    // Exercise the real menu and buttons with isolated preferences. No event
    // tap was installed, so even simulated UI activation cannot change levels.
    NSMenu *menu = [self edgeMenu];
    assert(menu && controlsItem.state == NSControlStateValueOn && controlsToggle.enabled);
    assert([edgeItems[LeftSide].title containsString:@"亮度"] &&
           [edgeItems[RightSide].title containsString:@"音量"]);
    assert([edgeItems[TopSide].title containsString:@"0%"]);
    [controlsToggle performClick:nil];
    assert(!edgeLayout.enabled && !map.edgeLayout.enabled && controlsItem.state == NSControlStateValueOff);
    assert(margin.left == .15 && margin.top == 0 && edgeLayout.actions[LeftSide] == AdjustBrightness);
    [menu performActionForItemAtIndex:0];
    assert(controlsToggle.state == NSControlStateValueOn && sameLayout(edgeLayout, presetLayout(presets[0])));
    [edgeItems[BottomSide].submenu performActionForItemAtIndex:AdjustBrightness];
    assert(edgePickers[BottomSide].indexOfSelectedItem == AdjustBrightness && margin.bottom == .15 &&
           !margin.top);
    [edgePickers[BottomSide] selectItemAtIndex:AdjustVolume];
    assert([edgePickers[BottomSide] sendAction:edgePickers[BottomSide].action to:self]);
    assert([edgeItems[BottomSide].submenu itemAtIndex:AdjustVolume].state == NSControlStateValueOn);
    [edgeItems[BottomSide].submenu performActionForItemAtIndex:ProtectOnly];
    assert(margin.bottom == .15 && edgeLayout.actions[BottomSide] == ProtectOnly);
    sliders[LeftSide].integerValue = 21;
    [self update:sliders[LeftSide]];
    for (int i = 0; i < presetCount; i++) {
        NSMenu *m = i % 2 ? presetsItem.submenu : presetButton.menu;
        NSInteger idx = [m indexOfItemWithTitle:presetName(presets[i])];
        assert(idx >= 0);
        [m performActionForItemAtIndex:idx];
        assert(sameLayout(edgeLayout, presetLayout(presets[i])) &&
               sameLayout(edgeLayout, readEdgeLayout(sample)));
        assert(margin.left == .21 && margin.right == .15);
    }
    assert(margin.top == .15 && margin.bottom == .15);
    [presetButton.menu
        performActionForItemAtIndex:[presetButton.menu indexOfItemWithTitle:@"关闭调节，保留防误触"]];
    assert(!edgeLayout.enabled && !controlsToggle.state && !map.edgeLayout.enabled);
    assert([instructions.stringValue containsString:@"仅防误触"]);
    assert(margin.left == .21 && margin.top == .15 && margin.bottom == .15 && margin.right == .15);
    motion.state = NSControlStateValueOff;
    [self refreshChoices];
    assert(!controlsItem.enabled && !controlsToggle.enabled && !edgePickers[0].enabled);
    assert(!activeLayout.enabled && !tap);
    LevelHUD *testPanel = [LevelHUD new];
    assert(testPanel.ignoresMouseEvents && !testPanel.canBecomeKeyWindow && !testPanel.canBecomeMainWindow);
    assert(!levelMessage(AdjustBrightness, LevelOK) && levelMessage(AdjustVolume, OutputMuted));
    [sample removePersistentDomainForName:suite];
    filtering = NO;
    pad = NULL;
    wanted = NO;
    [self render];
    assert([run.title isEqualToString:@"开始过滤"]);
    puts("PASS six appearance switches, slider mapping, five presets, menu and window synchronization, "
         "independent controls, HUD focus");
}
@end
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        App *delegate = [App new];
        [delegate exercise];
        return 0;
    }
}
