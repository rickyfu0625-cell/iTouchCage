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
static void choose(NSMenu *menu, NSString *name) {
    NSInteger i = [menu indexOfItemWithTitle:name];
    assert(i >= 0 && [menu itemAtIndex:i].enabled);
    [menu performActionForItemAtIndex:i];
}
static void snapshot(NSView *surface, NSString *name) {
    const char *out = getenv("ITOUCHCAGE_PREVIEWS");
    if (!out)
        return;
    [surface layoutSubtreeIfNeeded];
    [surface displayIfNeeded];
    [surface.effectiveAppearance performAsCurrentDrawingAppearance:^{
        NSBitmapImageRep *rep = [surface bitmapImageRepForCachingDisplayInRect:surface.bounds];
        [surface cacheDisplayInRect:surface.bounds toBitmapImageRep:rep];
        NSBitmapImageRep *clean = [rep bitmapImageRepByConvertingToColorSpace:NSColorSpace.sRGBColorSpace
                                                              renderingIntent:NSColorRenderingIntentDefault];
        NSString *dest = [[NSString stringWithUTF8String:out] stringByAppendingPathComponent:name];
        assert([[clean representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:dest
                                                                                         atomically:YES]);
    }];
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
    PadState *ext = &pads[ExternalPad], *builtin = &pads[BuiltInPad];
    assert(selected == ExternalPad && map.kind == selected && menuMark().isTemplate);
    assert(ext->margin.left == .15 && ext->margin.right == .15 && ext->margin.top == 0 &&
           !ext->margin.bottom);
    assert(builtin->margin.left == .1 && builtin->margin.right == .1);
    assert(builtin->enabled && ext->enabled && builtin->motion && ext->motion);
    EdgeLayout preset = presetLayout(presets[0]);
    preset.haptics = YES;
    assert(sameLayout(map.edgeLayout, preset));
    loaded = wanted = YES;
    ext->device = (void *)0x121;
    ext->target = 9001;
    authorized = NO;
    [self render];
    assert(!grant.hidden && !locate.hidden && run.hidden);
    snapshot(win.contentView, @"permission.png");
    for (int i = 0; i < SideCount; i++) {
        editingSide = i;
        [self refreshEditor];
        widthSlider.integerValue = (int[]){15, 15, 10, 16}[i];
        assert([widthSlider sendAction:widthSlider.action to:self]);
    }
    Margins margin = ext->margin;
    assert(margin.left == .15 && margin.right == .15 && margin.top == .10 && margin.bottom == .16);
    assert(inBand(CGPointMake(.5, .91), margin) && !inBand(CGPointMake(.5, .89), margin));
    assert(inBand(CGPointMake(.5, .15), margin) && !inBand(CGPointMake(.5, .17), margin));
    assert([map edgeAtPoint:NSMakePoint(15, 220)] == LeftSide);
    assert([map edgeAtPoint:NSMakePoint(430, 120)] == RightSide);
    assert([map edgeAtPoint:NSMakePoint(210, 250)] == TopSide);
    assert([map edgeAtPoint:NSMakePoint(210, 20)] == BottomSide);
    assert([map edgeAtPoint:NSMakePoint(210, 130)] == SideCount);
    authorized = filtering = includeMotion = YES;
    Touch samplePoints[] = {{.ident = 1, .x = .45, .y = .55, .state = 4},
                            {.ident = 2, .x = .57, .y = .61, .state = 4},
                            {.ident = 3, .x = .93, .y = .07, .state = 4}};
    frame(ext->device, samplePoints, 3, 0, 0);
    [self render];
    assert(grant.hidden && locate.hidden && [instructions.stringValue containsString:@"中间双指"]);
    assert(run.hidden && [status isEqualToString:@"正在过滤"]);
    for (int i = TopSide; i <= BottomSide; i++) {
        editingSide = i;
        widthSlider.integerValue = 0;
        [self editWidth:widthSlider];
    }
    [self dismissEditor:nil];
    frame(ext->device, samplePoints, 2, 0, 0);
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
            if (i < 2)
                snapshot(surface, dark ? @"settings-dark.png" : @"settings-light.png");
            assert((dark && bg < .37 && ink > .72) || (!dark && bg > .74 && ink < .33));
        }
    }
    // Exercise the real menu and buttons with isolated preferences. No event
    // tap was installed, so even simulated UI activation cannot change levels.
    frame(ext->device, NULL, 0, 0, 0);
    [self render];
    NSMenu *menu = [self deviceMenu:ExternalPad quick:YES];
    assert([menu itemWithTitle:@"双指调节"].state && [menu itemWithTitle:@"启用过滤"].state);
    assert([menu itemWithTitle:@"左侧    亮度    15%"].submenu);
    assert([menu itemWithTitle:@"右侧    音量    15%"].submenu);
    [modeBar.buttons[0] performClick:nil];
    assert(!configs[ExternalPad].layout.enabled && !map.edgeLayout.enabled && modeBar.index == 0);
    assert(ext->margin.left == .15 && configs[ExternalPad].layout.actions[0] == AdjustBrightness);
    editingSide = LeftSide;
    [self refreshEditor];
    assert(functions.hidden && editor.contentSize.height < 160 && NSMaxY(editorHeading.frame) < 150);
    choose(menu, @"双指调节");
    assert(sameLayout(map.edgeLayout, preset) && !functions.hidden && editor.contentSize.height >= 200);
    // Render the popover contents in an off-screen host, never order it front.
    if (getenv("ITOUCHCAGE_PREVIEWS")) {
        NSWindow *host = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 280, 202)
                                                     styleMask:NSWindowStyleMaskBorderless
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO];
        host.contentView = [[SettingsSurface alloc] initWithFrame:host.contentView.bounds];
        NSView *body = editor.contentViewController.view;
        body.frame = host.contentView.bounds;
        [host.contentView addSubview:body];
        snapshot(host.contentView, @"editor.png");
        [body removeFromSuperview];
    }
    editingSide = BottomSide;
    [self refreshEditor];
    choose([menu itemWithTitle:@"下沿    正常响应    0%"].submenu, @"亮度");
    assert(functions.index == AdjustBrightness && ext->margin.bottom == .15 && !ext->margin.top);
    [functions.buttons[AdjustVolume] performClick:nil];
    assert(functions.index == AdjustVolume && captions[BottomSide].assignment == AdjustVolume);
    NSMenu *bottom = [[self deviceMenu:ExternalPad quick:YES] itemWithTitle:@"下沿    音量    15%"].submenu;
    assert([bottom itemWithTitle:@"音量"].state);
    choose(bottom, @"仅防误触");
    assert(ext->margin.bottom == .15 && map.edgeLayout.actions[BottomSide] == ProtectOnly);
    editingSide = LeftSide;
    [self refreshEditor];
    widthSlider.integerValue = 21;
    [self editWidth:widthSlider];
    for (int i = 0; i < presetCount; i++) {
        NSMenu *list = [[self deviceMenu:ExternalPad quick:i % 2] itemWithTitle:@"常用组合"].submenu;
        choose(list, presetName(presets[i]));
        EdgeLayout expected = presetLayout(presets[i]);
        expected.haptics = YES;
        assert(sameLayout(map.edgeLayout, expected) &&
               sameLayout(expected, readOptions(sample, ExternalPad).layout));
        assert(ext->margin.left == .21 && ext->margin.right == .15);
    }
    assert(ext->margin.top == .15 && ext->margin.bottom == .15);
    snapshot(surface, @"all-edges.png");
    choose(menu, @"仅防误触");
    assert([instructions.stringValue containsString:@"仅防误触"] && !map.edgeLayout.enabled);
    assert(ext->margin.left == .21 && ext->margin.top == .15 && ext->margin.bottom == .15);
    choose(menu, @"过滤边缘移动和滚动");
    assert(!modeBar.buttons[1].enabled && !ext->motion && !ext->layout.enabled && !tap);
    assert(![[self deviceMenu:ExternalPad quick:YES] itemWithTitle:@"单指调节"].enabled);
    [deviceBar.buttons[0] performClick:nil];
    assert(selected == BuiltInPad && map.kind == BuiltInPad && editingSide == -1);
    assert(modeBar.index == 2 && builtin->motion && [map.notice containsString:@"未连接"]);
    builtin->device = (void *)0x122;
    builtin->target = 9002;
    [modeBar.buttons[1] performClick:nil];
    assert(modeBar.index == 1 && map.edgeLayout.single && !map.notice);
    assert([sample boolForKey:@"BuiltIn.SingleFinger"] && ![sample boolForKey:@"SingleFinger"]);
    assert(captions[LeftSide].percent == 10 && [instructions.stringValue containsString:@"从边缘起滑"]);
    snapshot(surface, @"builtin-single.png");
    [padSwitch performClick:nil];
    assert(!builtin->enabled && ext->enabled && [map.notice containsString:@"已关闭"]);
    [padSwitch performClick:nil];
    assert(builtin->enabled && modeBar.index == 1 && !map.notice);
    NSMenu *inside = [self deviceMenu:BuiltInPad quick:YES];
    choose(inside, @"调节时提供触感反馈");
    assert(!readOptions(sample, BuiltInPad).layout.haptics &&
           readOptions(sample, ExternalPad).layout.haptics);
    choose(menu, @"启用过滤");
    assert(!ext->enabled && builtin->enabled && selected == BuiltInPad && padSwitch.state);
    assert(deviceBar.buttons[1].off && !deviceBar.buttons[0].off);
    assert([deviceBar.buttons[1].accessibilityLabel containsString:@"过滤已关"]);
    [deviceBar.buttons[1] performClick:nil];
    assert(modeBar.index == 0 && !padSwitch.state && captions[LeftSide].percent == 21);
    assert(selected == ExternalPad && !map.edgeLayout.enabled && !ext->motion);
    assert(!tap && !levelPanel);
    LevelHUD *testPanel = [LevelHUD new];
    assert(testPanel.ignoresMouseEvents && !testPanel.canBecomeKeyWindow && !testPanel.canBecomeMainWindow);
    assert(!levelMessage(AdjustBrightness, LevelOK) && levelMessage(AdjustVolume, OutputMuted));
    [sample removePersistentDomainForName:suite];
    filtering = NO;
    ext->device = builtin->device = NULL;
    wanted = NO;
    [self render];
    assert(!run.hidden && [run.title isEqualToString:@"恢复全部"] && grant.hidden);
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
