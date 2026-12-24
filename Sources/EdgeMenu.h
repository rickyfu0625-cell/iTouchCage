// The window and menu operate on the same layout. A disabled master switch
// retains every individual assignment, and never changes the guard widths.
- (void)addPresetsTo:(NSMenu *)menu {
    menu.autoenablesItems = NO;
    for (int i = 0; i < presetCount; i++) {
        if (i == 2)
            [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *item = [menu addItemWithTitle:presetName(presets[i])
                                           action:@selector(applyPreset:)
                                    keyEquivalent:@""];
        item.target = self;
        item.tag = i;
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *off = [menu addItemWithTitle:@"关闭调节，保留防误触"
                                      action:@selector(disableControls:)
                               keyEquivalent:@""];
    off.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"组合会将所选边的 0% 宽度设为 15%" action:nil keyEquivalent:@""].enabled = NO;
}
- (NSMenu *)edgeMenu {
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    controlsItem = [menu addItemWithTitle:@"启用双指调节"
                                   action:@selector(toggleControls:)
                            keyEquivalent:@""];
    controlsItem.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    for (int i = 0; i < SideCount; i++) {
        NSMenuItem *parent = [menu addItemWithTitle:sideName(i) action:nil keyEquivalent:@""];
        edgeItems[i] = parent;
        parent.submenu = [[NSMenu alloc] initWithTitle:sideName(i)];
        parent.submenu.autoenablesItems = NO;
        for (int k = 0; k < ActionCount; k++) {
            NSMenuItem *item = [parent.submenu addItemWithTitle:actionName(k)
                                                         action:@selector(selectEdgeItem:)
                                                  keyEquivalent:@""];
            item.image = symbolImage(actionSymbol(k), 13, nil);
            item.target = self;
            item.tag = i * ActionCount + k;
        }
    }
    [menu addItem:NSMenuItem.separatorItem];
    presetsItem = [menu addItemWithTitle:@"常用组合" action:nil keyEquivalent:@""];
    presetsItem.submenu = [NSMenu new];
    [self addPresetsTo:presetsItem.submenu];
    NSMenuItem *settings = [menu addItemWithTitle:@"自定义边缘与宽度…"
                                           action:@selector(show:)
                                    keyEquivalent:@""];
    settings.target = self;
    [self refreshChoices];
    return menu;
}
- (void)refreshChoices {
    BOOL supports = motion.state == NSControlStateValueOn;
    BOOL on = supports && edgeLayout.enabled;
    controlsToggle.enabled = controlsItem.enabled = supports;
    controlsToggle.state = controlsItem.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    presetButton.enabled = presetsItem.enabled = supports;
    for (int i = 0; i < SideCount; i++) {
        EdgeAction a = edgeLayout.actions[i];
        [edgePickers[i] selectItemAtIndex:a];
        edgePickers[i].enabled = edgeItems[i].enabled = supports;
        ((WidthCell *)sliders[i].cell).tint = on ? a : ProtectOnly;
        sliders[i].needsDisplay = YES;
        edgePickers[i].needsDisplay = YES;
        int width = (int)round(sliders[i].doubleValue);
        ((ActionPicker *)edgePickers[i]).dormant = !on || !width;
        NSString *suffix = width ? [NSString stringWithFormat:@"%d%%", width] : @"0%";
        edgeItems[i].title =
            [NSString stringWithFormat:@"%@    %@    %@", sideName(i), actionName(a), suffix];
        edgeItems[i].image = symbolImage(actionSymbol(a), 13, nil);
        for (NSMenuItem *it in edgeItems[i].submenu.itemArray)
            it.state = (it.tag % ActionCount == a) ? NSControlStateValueOn : NSControlStateValueOff;
        edgePickers[i].toolTip = [NSString
            stringWithFormat:@"%@。%@", i < 2 ? @"双指上滑增加，下滑减少" : @"双指右滑增加，左滑减少",
                             !width ? @"选择调节功能后，宽度将设为 15%"
                                    : (!on ? @"选择亮度或音量会开启双指调节"
                                           : @"选择「仅防误触」可关闭这条边的调节")];
    }
    BOOL any = NO, guards = NO;
    for (int i = 0; i < SideCount; i++) {
        guards |= sliders[i].doubleValue > 0;
        any |= edgeLayout.actions[i] != ProtectOnly && sliders[i].doubleValue > 0;
    }
    if (!guards)
        gestureHint = @"四边宽度均为 0%，调大宽度可开启防误触。";
    else if (!supports)
        gestureHint = @"请在齿轮设置中启用光标移动和滚动过滤。";
    else if (!on || !any)
        gestureHint = @"仅防误触，中间区域正常响应";
    else
        gestureHint = @"双指沿边滑动，上滑或右滑增加";
    instructions.stringValue = gestureHint;
    EdgeLayout shown = edgeLayout;
    shown.enabled = on;
    map.edgeLayout = shown;
    map.needsDisplay = YES;
}
- (void)saveChoices {
    [prefs setBool:edgeLayout.enabled forKey:@"EdgeControls"];
    for (int i = 0; i < SideCount; i++)
        [prefs setInteger:edgeLayout.actions[i] forKey:actionKey(i)];
    [self update:self];
    [self render];
}
- (void)toggleControls:(id)sender {
    edgeLayout.enabled =
        sender == controlsToggle ? controlsToggle.state == NSControlStateValueOn : !edgeLayout.enabled;
    [self saveChoices];
}
- (void)disableControls:(id)sender {
    edgeLayout.enabled = NO;
    [self saveChoices];
}
- (void)setEdge:(int)i action:(EdgeAction)a {
    if (i < 0 || i >= SideCount || a < ProtectOnly || a >= ActionCount)
        return;
    edgeLayout.actions[i] = a;
    if (a != ProtectOnly) {
        edgeLayout.enabled = YES;
        if (sliders[i].doubleValue < .5)
            sliders[i].doubleValue = 15;
    }
    [self saveChoices];
}
- (void)selectEdgeItem:(NSMenuItem *)item {
    [self setEdge:(int)item.tag / ActionCount action:(EdgeAction)(item.tag % ActionCount)];
}
- (void)chooseAction:(NSPopUpButton *)sender {
    [self setEdge:(int)sender.tag action:(EdgeAction)sender.indexOfSelectedItem];
}
- (void)applyPreset:(NSMenuItem *)item {
    if (item.tag < 0 || item.tag >= presetCount)
        return;
    EdgePreset p = presets[item.tag];
    edgeLayout = presetLayout(p);
    for (int i = 0; i < SideCount; i++)
        if (edgeLayout.actions[i] != ProtectOnly && sliders[i].doubleValue < .5)
            sliders[i].doubleValue = 15;
    [self saveChoices];
}
