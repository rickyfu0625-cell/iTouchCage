#import "Mark.h"
#import <ServiceManagement/ServiceManagement.h>

static int displayArea(PadState *ctx, Contacts c) {
    if (!c.count)
        return 0;
    if (c.adjusting == AdjustBrightness)
        return 7;
    if (c.adjusting == AdjustVolume)
        return 8;
    if (c.controlScroll)
        return 9;
    if (!c.edge)
        return 1;
    if (ctx->motion && ctx->drag.active && dragOutside(ctx, c) &&
        (ctx->held[0] || now() - ctx->drag.last < .15))
        return 4;
    if (!interior(c))
        return 2;
    if (interior(c) == 1)
        return 3;
    if (interior(c) == 2)
        return 5;
    return 6;
}

static BOOL shouldPulse(LevelRequest r, LevelStatus state, BOOL changed, double time) {
    if (!r.haptics || state != LevelOK || !changed || !r.id || r.id != liveStroke || time < r.changed ||
        time - r.changed > .18 || !r.owner || !r.owner->canPulse)
        return NO;
    // AppKit selects the current input device. Avoid ambiguous feedback when
    // the user moves both pads, or when the original fingers have lifted.
    os_unfair_lock_lock(&lock);
    PadState *other = &pads[1 - kindOfPad(r.owner)];
    BOOL active = request.id == r.id && r.owner->gesture.phase == Adjusting &&
                  r.owner->contacts.adjusting == r.action &&
                  !(other->contacts.count && other->lastMovement > r.changed);
    os_unfair_lock_unlock(&lock);
    return active;
}
static void pulse(void) {
    [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternLevelChange
                                                     performanceTime:NSHapticFeedbackPerformanceTimeNow];
}
static void (*performPulse)(void) = pulse;

@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSPopoverDelegate> {
    NSWindow *win;
    MapView *map;
    ChoiceBar *deviceBar, *modeBar, *functions;
    NSButton *padSwitch, *grant, *locate, *run, *closeEditor, *more;
    EdgeCaption *captions[SideCount];
    NSPopover *editor;
    int editingSide;
    NSSlider *widthSlider;
    NSTextField *deviceLabel, *editorHeading, *editorDetail, *widthValue, *instructions;
    NSString *gestureHint, *status;
    LevelHUD *levelPanel;
    NSStatusItem *tray;
    NSMenuItem *summary, *toggleItem, *loginItem, *permissionItem, *trayPads[PadCount];
    BOOL loaded, started, wanted, authorized, problem;
    double nativeIndicatorUntil;
    EdgeAction nativeAction;
    double checkAt, retryAt, scanAt, lastDrawnFrame;
    int lastArea;
    PadKind selected;
    PadOptions configs[PadCount];
    NSUserDefaults *prefs;
}
@end
@implementation App
#include "EdgeMenu.h"
- (NSTextField *)label:(NSString *)s rect:(NSRect)r size:(CGFloat)sz bold:(BOOL)bold {
    NSTextField *l = [NSTextField labelWithString:s];
    l.frame = r;
    l.font = [NSFont systemFontOfSize:sz weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    if (!bold)
        l.textColor = NSColor.secondaryLabelColor;
    [win.contentView addSubview:l];
    return l;
}
- (void)show:(id)obj {
    [NSApp activateIgnoringOtherApps:YES];
    [win makeKeyAndOrderFront:nil];
    if (win.miniaturized)
        [win deminiaturize:nil];
    [self refresh:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)b {
    [self show:nil];
    return YES;
}
- (void)feedback:(LevelRequest)r
          status:(LevelStatus)state
           value:(double)value
          native:(BOOL)native
         changed:(BOOL)changed {
    if (!filtering || !r.owner || !r.owner->enabled || !r.owner->motion || !r.owner->device ||
        !configs[kindOfPad(r.owner)].layout.enabled || (liveStroke && liveStroke != r.id))
        return;
    if (shouldPulse(r, state, changed, now()))
        performPulse();
    if (native && state == LevelOK) {
        nativeIndicatorUntil = now() + 1.1;
        nativeAction = r.action;
        [levelPanel orderOut:nil];
        return;
    }
    // A final fractional step at a limit can use the direct backend while
    // macOS is still showing the indicator for the last full step.
    if (state == LevelOK && r.action == nativeAction && now() < nativeIndicatorUntil)
        return;
    if (!levelPanel)
        levelPanel = [LevelHUD new];
    [levelPanel present:r.action status:state value:value];
}
- (void)syncLogin {
    SMAppServiceStatus s = SMAppService.mainAppService.status;
    BOOL pending = s == SMAppServiceStatusRequiresApproval;
    loginItem.state = s == SMAppServiceStatusEnabled ? NSControlStateValueOn
                      : pending                      ? NSControlStateValueMixed
                                                     : NSControlStateValueOff;
    loginItem.title = pending ? @"登录时自动启动（等待系统允许）" : @"登录时自动启动";
}
- (void)changeLogin:(id)obj {
    SMAppService *svc = SMAppService.mainAppService;
    NSError *error = nil;
    BOOL remove = svc.status == SMAppServiceStatusEnabled || svc.status == SMAppServiceStatusRequiresApproval;
    BOOL ok = remove ? [svc unregisterAndReturnError:&error] : [svc registerAndReturnError:&error];
    [self syncLogin];
    if (!remove && svc.status == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
    } else if (!ok || ((svc.status == SMAppServiceStatusEnabled) == remove)) {
        NSAlert *a = [NSAlert new];
        a.messageText = @"未能更改登录启动设置";
        a.informativeText =
            error.localizedDescription ?: @"系统尚未确认变更，请在「通用 → 登录项与扩展」查看。";
        [a addButtonWithTitle:@"打开登录项"];
        [a addButtonWithTitle:@"关闭"];
        [NSApp activateIgnoringOtherApps:YES];
        if ([a runModal] == NSAlertFirstButtonReturn)
            [SMAppService openSystemSettingsLoginItems];
    }
}
- (void)menuWillOpen:(NSMenu *)menu {
    [self syncLogin];
    [self render];
    for (int i = 0; i < PadCount; i++) {
        NSString *state = !configs[i].enabled ? @"已关闭" : !pads[i].device ? @"未连接" : @"";
        trayPads[i].title =
            state.length ? [NSString stringWithFormat:@"%@    %@", padName(i), state] : padName(i);
        trayPads[i].submenu = [self deviceMenu:i quick:YES];
    }
}
- (void)showOptions:(NSButton *)sender {
    [self dismissEditor:nil];
    [self syncLogin];
    [self render];
    NSMenu *menu = [self deviceMenu:selected quick:NO];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:loginItem.copy];
    [self addItem:menu title:@"重新识别触控板" selector:@selector(connect:) kind:selected tag:0];
    [self addItem:menu title:toggleItem.title selector:@selector(toggle:) kind:selected tag:0];
    [menu addItem:NSMenuItem.separatorItem];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    NSString *line = [NSString stringWithFormat:@"iTouchCage %@   ·   %@", version, status];
    [self addItem:menu title:line selector:NULL kind:selected tag:0];
    if (filtering) {
        NSString *stats = [NSString stringWithFormat:@"拦截   点按 %lld   移动 %lld   滚动 %lld", blockedDown,
                                                     blockedMove, blockedScroll];
        [self addItem:menu title:stats selector:NULL kind:selected tag:0];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(-160, NSMaxY(sender.bounds) + 4) inView:sender];
}
- (void)makeTray {
    tray = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    tray.button.title = @"";
    tray.button.imagePosition = NSImageOnly;
    tray.button.image = menuMark();
    [tray.button setAccessibilityLabel:@"iTouchCage"];
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.delegate = self;
    summary = [m addItemWithTitle:@"iTouchCage" action:nil keyEquivalent:@""];
    summary.enabled = NO;
    [m addItem:NSMenuItem.separatorItem];
    for (int i = PadCount - 1; i >= 0; i--) {
        trayPads[i] = [m addItemWithTitle:padName(i) action:nil keyEquivalent:@""];
        trayPads[i].submenu = [self deviceMenu:i quick:YES];
    }
    [m addItemWithTitle:@"过滤设置…" action:@selector(show:) keyEquivalent:@","].target = self;
    [m addItem:NSMenuItem.separatorItem];
    toggleItem = [self addItem:m title:@"暂停全部" selector:@selector(toggle:) kind:selected tag:0];
    permissionItem = [self addItem:m
                             title:@"打开授权设置…"
                          selector:@selector(permission:)
                              kind:selected
                               tag:0];
    loginItem = [self addItem:m title:@"登录时自动启动" selector:@selector(changeLogin:) kind:selected tag:0];
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"退出 iTouchCage" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    tray.menu = m;
}
- (void)disconnect {
    stopFilter();
    for (int i = 0; i < PadCount; i++)
        detachPad(&pads[i]);
    failed = NO;
}
- (void)connect:(id)obj {
    if (obj)
        [self disconnect];
    if (loaded)
        discoverPads();
    scanAt = now() + 4;
    checkAt = now() + 1;
    problem = NO;
    retryAt = 0;
    lastDrawnFrame = -1;
    [self reconcile];
}
- (void)render {
    PadState *ctx = &pads[selected];
    BOOL needs = wanted && (configs[0].enabled || configs[1].enabled) && !authorized;
    BOOL any = (pads[0].target && pads[0].enabled) || (pads[1].target && pads[1].enabled);
    NSString *notice = nil;
    NSString *hint = gestureHint;
    if (!loaded) {
        status = @"系统接口不可用";
        hint = @"当前 macOS 未提供所需接口，过滤已停止";
    } else if (!wanted) {
        status = @"已暂停全部过滤";
        hint = @"两块触控板均已暂停";
    } else if (needs) {
        status = @"等待系统授权";
        hint = @"允许 iTouchCage 控制本机后，过滤会自动开始";
    } else if (problem || (!filtering && any)) {
        status = @"正在重试过滤";
        hint = @"请检查系统控制权限，或重新识别触控板";
    } else if (!configs[0].enabled && !configs[1].enabled) {
        status = @"过滤已关闭";
    } else if (!any) {
        status = @"等待可用触控板";
    } else {
        status = @"正在过滤";
    }
    if (!wanted)
        notice = @"已暂停全部过滤";
    else if (!configs[selected].enabled)
        notice = @"过滤已关闭";
    else if (!loaded || needs || problem)
        notice = status;
    else if (!ctx->device) {
        notice = [padName(selected) stringByAppendingString:@"未连接"];
        hint = @"可以先设置，连接后自动生效";
    }
    Contacts c = readContacts(ctx);
    lastArea = displayArea(ctx, c);
    if (!notice && filtering && lastArea && ctx->enabled) {
        hint = (@[
            @"", @"中间区域正常响应", @"边缘触点已忽略", @"中间单指正常响应", @"三指越界，拖移暂停",
            @"中间双指正常滚动", @"中间手势正常响应", @"正在调节亮度", @"正在调节音量", @"调节结束，请抬手"
        ])[lastArea];
    } else if (!notice && filtering && restoreError) {
        hint = @"光标同步失败，请检查系统授权";
    } else if (!notice && filtering && unconfirmed && !matched) {
        hint = @"未能确认设备来源，已放行。可在更多菜单中重新识别";
    }
    if (![map.notice isEqualToString:notice] && (map.notice || notice)) {
        map.notice = notice;
        map.needsDisplay = YES;
    }
    [map setAccessibilityLabel:notice ?: [padName(selected) stringByAppendingString:@"实时触点与边缘功能"]];
    instructions.stringValue = hint ?: @"";
    toggleItem.title = wanted ? @"暂停全部" : @"恢复全部";
    toggleItem.enabled = loaded;
    run.hidden = wanted;
    locate.hidden = grant.hidden = !needs && !problem;
    permissionItem.hidden = !needs && !problem;
    summary.title = [@"iTouchCage  ·  " stringByAppendingString:status];
    tray.button.toolTip = summary.title;
    [tray.button setAccessibilityHelp:status];
}
- (void)reconcile {
    authorized = AXIsProcessTrusted();
    BOOL any = NO, motionNeeded = NO;
    for (int k = 0; k < PadCount; k++) {
        PadOptions p = configs[k];
        if (p.enabled && pads[k].device && (p.width[0] || p.width[1] || p.width[2] || p.width[3])) {
            any = YES;
            motionNeeded |= p.motion;
        }
    }
    BOOL shouldRun = authorized && wanted && any && loaded;
    if (!shouldRun || failed || (tap && (!CGEventTapIsEnabled(tap) || motionNeeded != includeMotion))) {
        if (tap || filtering || failed)
            stopFilter();
        failed = NO;
        problem = NO;
    }
    if (shouldRun && !filtering && now() >= retryAt) {
        includeMotion = motionNeeded;
        problem = !enableFilter();
        retryAt = problem ? now() + 3 : 0;
    }
    for (int i = 0; i < PadCount; i++)
        applyPadOptions(&pads[i], configs[i], filtering);
    if (!filtering)
        [levelPanel orderOut:nil];
    [self render];
}
- (void)reveal:(id)obj {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ NSBundle.mainBundle.bundleURL ]];
}
- (void)permission:(id)obj {
    if (!AXIsProcessTrusted())
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)
                                          @{(__bridge NSString *)kAXTrustedCheckOptionPrompt : @YES});
    NSURL *url = [NSURL
        URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (![NSWorkspace.sharedWorkspace openURL:url]) {
        [self show:nil];
        instructions.stringValue =
            @"请手动打开「系统设置 → 隐私与安全性 → 系统与 App 保护覆盖」并允许本应用。";
    }
}
- (void)toggle:(id)obj {
    wanted = !wanted;
    [prefs setBool:wanted forKey:@"Enabled"];
    retryAt = 0;
    [self reconcile];
    if (wanted && !authorized)
        [self permission:nil];
}
- (void)refresh:(id)obj {
    double time = now();
    if (time >= checkAt || failed) {
        checkAt = time + 1;
        BOOL missing = NO;
        for (int i = 0; i < PadCount; i++) {
            if (pads[i].device && !devicePresent(&pads[i])) {
                detachPad(&pads[i]);
                lastDrawnFrame = -1;
                scanAt = retryAt = 0;
            }
            missing |= !pads[i].device;
        }
        if (missing && loaded && time >= scanAt)
            [self connect:nil];
        else
            [self reconcile];
    }
    if (win.visible && !win.miniaturized) {
        PadState *ctx = &pads[selected];
        Contacts c = readContacts(ctx);
        if (lastDrawnFrame != c.frameTime) {
            if (displayArea(ctx, c) != lastArea)
                [self render];
            lastDrawnFrame = c.frameTime;
            map.needsDisplay = YES;
        }
    }
}
#include "Window.h"
