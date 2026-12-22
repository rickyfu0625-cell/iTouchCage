- (void)buildSettingsWithDefaults:(NSUserDefaults *)defaults {
    NSMenu *menu = [NSMenu new], *sub = [NSMenu new];
    NSMenuItem *item = [NSMenuItem new];
    [menu addItem:item];
    item.submenu = sub;
    [sub addItemWithTitle:@"退出 iTouchCage" action:@selector(terminate:) keyEquivalent:@"q"];
    NSApp.mainMenu = menu;
    win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 612, 516)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                NSWindowStyleMaskMiniaturizable
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    win.title = version.length ? [NSString stringWithFormat:@"iTouchCage  ·  %@", version] : @"iTouchCage";
    win.delegate = self;
    win.releasedWhenClosed = NO;
    win.contentView = [[SettingsSurface alloc] initWithFrame:win.contentView.bounds];
    activeColor =
        [NSColor colorWithName:nil
               dynamicProvider:^NSColor *(NSAppearance *appearance) {
                   NSAppearanceName match = [appearance
                       bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
                   return [match isEqual:NSAppearanceNameDarkAqua]
                              ? [NSColor colorWithSRGBRed:.29 green:.86 blue:.49 alpha:1]
                              : [NSColor colorWithSRGBRed:.02 green:.40 blue:.20 alpha:1];
               }];
    waitingColor =
        [NSColor colorWithName:nil
               dynamicProvider:^NSColor *(NSAppearance *appearance) {
                   NSAppearanceName match = [appearance
                       bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
                   return [match isEqual:NSAppearanceNameDarkAqua]
                              ? [NSColor colorWithSRGBRed:1 green:.69 blue:.30 alpha:1]
                              : [NSColor colorWithSRGBRed:.61 green:.27 blue:.02 alpha:1];
               }];
    [self label:@"外接妙控板" rect:NSMakeRect(24, 375, 310, 32) size:23 bold:YES];
    [self label:@"边缘可放手掌，中间双指照常滚动。三指拖移时，任一指越界就暂停。"
           rect:NSMakeRect(25, 348, 535, 22)
           size:14
           bold:NO];
    NSButton *scan = [NSButton buttonWithTitle:@"重新识别" target:self action:@selector(connect:)];
    scan.frame = NSMakeRect(481, 373, 109, 33);
    [win.contentView addSubview:scan];
    map = [[MapView alloc] initWithFrame:NSMakeRect(24, 110, 316, 224)];
    [win.contentView addSubview:map];
    prefs = defaults;
    [prefs registerDefaults:@{@"Margin0" : @20, @"Margin1" : @20, @"Enabled" : @YES, @"FilterMotion" : @YES}];
    wanted = [prefs boolForKey:@"Enabled"];
    NSArray *names = @[ @"左侧", @"右侧", @"上沿（靠键盘）", @"下沿（靠身体）" ];
    for (int i = 0; i < 4; i++) {
        int y = 307 - i * 56;
        [self label:names[i] rect:NSMakeRect(366, y, 155, 21) size:14 bold:YES];
        numbers[i] = [self label:@"" rect:NSMakeRect(530, y, 55, 21) size:14 bold:NO];
        numbers[i].alignment = NSTextAlignmentRight;
        sliders[i] =
            [NSSlider sliderWithValue:[prefs integerForKey:[NSString stringWithFormat:@"Margin%d", i]]
                             minValue:0
                             maxValue:40
                               target:self
                               action:@selector(update:)];
        [sliders[i] setAccessibilityLabel:names[i]];
        sliders[i].frame = NSMakeRect(362, y - 26, 226, 24);
        sliders[i].continuous = YES;
        [win.contentView addSubview:sliders[i]];
    }
    [self update:nil];
    for (NSView *v in win.contentView.subviews) {
        v.frame = NSOffsetRect(v.frame, 0, 88);
    }
    status = [self label:@"" rect:NSMakeRect(25, 148, 368, 29) size:17 bold:YES];
    details = [self label:@"" rect:NSMakeRect(25, 117, 566, 24) size:13 bold:NO];
    motion = [NSButton checkboxWithTitle:@"同时过滤边缘的光标移动和滚动"
                                  target:self
                                  action:@selector(motionChange:)];
    motion.frame = NSMakeRect(24, 74, 340, 30);
    motion.state = [prefs boolForKey:@"FilterMotion"];
    [win.contentView addSubview:motion];
    login = [NSButton checkboxWithTitle:@"登录时自动启动" target:self action:@selector(changeLogin:)];
    login.frame = NSMakeRect(24, 38, 330, 30);
    login.allowsMixedState = YES;
    [win.contentView addSubview:login];
    [self label:@"关闭窗口后仍会运行。点菜单栏的妙控板图标可暂停或退出。"
           rect:NSMakeRect(25, 9, 547, 21)
           size:12
           bold:NO];
    grant = [NSButton buttonWithTitle:@"打开授权设置…" target:self action:@selector(permission:)];
    grant.frame = NSMakeRect(414, 71, 178, 39);
    grant.bezelColor = NSColor.controlAccentColor;
    [win.contentView addSubview:grant];
    locate = [NSButton buttonWithTitle:@"在访达中显示" target:self action:@selector(reveal:)];
    locate.frame = NSMakeRect(414, 145, 178, 36);
    [win.contentView addSubview:locate];
    grant.toolTip = @"全局过滤需要系统控制权限，权限范围较大。请确认信任此应用后再允许。";
    run = [NSButton buttonWithTitle:@"开始过滤" target:self action:@selector(toggle:)];
    run.frame = NSMakeRect(414, 33, 178, 39);
    [win.contentView addSubview:run];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [self buildSettingsWithDefaults:NSUserDefaults.standardUserDefaults];
    [self makeTray];
    [self syncLogin];
    loaded = loadAPIs();
    [self connect:nil];
    [win center];
    NSTimer *timer = [NSTimer timerWithTimeInterval:1. / 20
                                             target:self
                                           selector:@selector(refresh:)
                                           userInfo:nil
                                            repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show"] || (wanted && !authorized) ||
        SMAppService.mainAppService.status != SMAppServiceStatusEnabled)
        [self show:nil];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
    return NO;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    [self disconnect];
    [NSStatusBar.systemStatusBar removeStatusItem:tray];
}
@end int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        __attribute__((objc_precise_lifetime)) App *a = [App new];
        NSApp.delegate = a;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp run];
        (void)a;
        return 0;
    }
}
