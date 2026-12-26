// Order matches the width sliders and their persisted Margin0...Margin3 keys.
typedef NS_ENUM(int, EdgeSide) { LeftSide, RightSide, TopSide, BottomSide, SideCount };
typedef NS_ENUM(int, EdgeAction) { ProtectOnly, AdjustBrightness, AdjustVolume, ActionCount };
typedef struct {
    BOOL enabled;
    EdgeAction actions[SideCount];
    BOOL single, haptics;
} EdgeLayout;

static NSString *sideName(int side) {
    static NSString *const names[SideCount] = {@"左侧", @"右侧", @"上沿", @"下沿"};
    return side >= 0 && side < SideCount ? names[side] : @"";
}
static NSString *actionName(EdgeAction action) {
    static NSString *const names[ActionCount] = {@"仅防误触", @"亮度", @"音量"};
    return action >= 0 && action < ActionCount ? names[action] : names[ProtectOnly];
}
static NSString *actionSymbol(EdgeAction action) {
    static NSString *const symbols[ActionCount] = {@"shield", @"sun.max.fill", @"speaker.wave.2.fill"};
    return action >= 0 && action < ActionCount ? symbols[action] : symbols[ProtectOnly];
}
static NSString *actionKey(int side) {
    static NSString *const keys[SideCount] = {@"LeftAction", @"RightAction", @"TopAction", @"BottomAction"};
    return keys[side];
}
static BOOL sameLayout(EdgeLayout a, EdgeLayout b) {
    return a.enabled == b.enabled && a.single == b.single && a.haptics == b.haptics &&
           !memcmp(a.actions, b.actions, sizeof a.actions);
}

typedef NS_ENUM(int, PadKind) { ExternalPad, BuiltInPad, PadCount };
static NSString *padName(PadKind kind) { return kind == BuiltInPad ? @"内置触控板" : @"外接妙控板"; }
typedef struct {
    BOOL enabled, motion;
    int width[SideCount];
    EdgeLayout layout;
} PadOptions;
static BOOL protectsEdges(PadOptions p) {
    return p.enabled && (p.width[LeftSide] || p.width[RightSide] || p.width[TopSide] || p.width[BottomSide]);
}

// Preserve the 2.8 external keys so an upgrade or rollback needs no destructive migration.
// Enabled remains the separate app-wide pause switch. No Bluetooth name or serial is stored.
static NSString *padKey(PadKind kind, NSString *key) {
    return kind == BuiltInPad ? [@"BuiltIn." stringByAppendingString:key] : key;
}
static NSString *widthKey(int i) { return [NSString stringWithFormat:@"Margin%d", i]; }
static BOOL boolSetting(NSUserDefaults *prefs, PadKind kind, NSString *key, BOOL fallback) {
    id raw = [prefs objectForKey:padKey(kind, key)];
    return [raw isKindOfClass:NSNumber.class] ? [raw boolValue] : fallback;
}
static PadOptions readOptions(NSUserDefaults *prefs, PadKind kind) {
    PadOptions p = {.enabled = boolSetting(prefs, kind, @"PadEnabled", YES),
                    .motion = boolSetting(prefs, kind, @"FilterMotion", YES)};
    p.layout.enabled = boolSetting(prefs, kind, @"EdgeControls", YES);
    p.layout.single = boolSetting(prefs, kind, @"SingleFinger", NO);
    p.layout.haptics = boolSetting(prefs, kind, @"Haptics", YES);
    for (int i = 0; i < SideCount; i++) {
        id width = [prefs objectForKey:padKey(kind, widthKey(i))];
        NSInteger initial = i < 2 ? (kind == BuiltInPad ? 10 : 15) : 0;
        NSInteger n = [width isKindOfClass:NSNumber.class] ? [width integerValue] : initial;
        p.width[i] = (int)MAX(0, MIN(40, n));
        id stored = [prefs objectForKey:padKey(kind, actionKey(i))];
        NSInteger raw = !stored                                 ? (i == LeftSide    ? AdjustBrightness
                                                                   : i == RightSide ? AdjustVolume
                                                                                    : ProtectOnly)
                        : [stored isKindOfClass:NSNumber.class] ? [stored integerValue]
                                                                : ProtectOnly;
        p.layout.actions[i] = raw >= 0 && raw < ActionCount ? (EdgeAction)raw : ProtectOnly;
    }
    return p;
}
// A continuous slider should only write the one key that actually changed.
static void storeNumber(NSUserDefaults *prefs, NSString *key, NSNumber *value) {
    if (![value isEqual:[prefs objectForKey:key]])
        [prefs setObject:value forKey:key];
}
static void saveOptions(NSUserDefaults *prefs, PadKind kind, PadOptions p) {
    storeNumber(prefs, padKey(kind, @"PadEnabled"), @(p.enabled));
    storeNumber(prefs, padKey(kind, @"FilterMotion"), @(p.motion));
    storeNumber(prefs, padKey(kind, @"EdgeControls"), @(p.layout.enabled));
    storeNumber(prefs, padKey(kind, @"SingleFinger"), @(p.layout.single));
    storeNumber(prefs, padKey(kind, @"Haptics"), @(p.layout.haptics));
    for (int i = 0; i < SideCount; i++) {
        storeNumber(prefs, padKey(kind, widthKey(i)), @(p.width[i]));
        storeNumber(prefs, padKey(kind, actionKey(i)), @(p.layout.actions[i]));
    }
}
typedef struct {
    EdgeSide first, second;
    EdgeAction a, b;
} EdgePreset;
static const EdgePreset presets[] = {
    {LeftSide, RightSide, AdjustBrightness, AdjustVolume},
    {LeftSide, RightSide, AdjustVolume, AdjustBrightness},
    {BottomSide, TopSide, AdjustBrightness, AdjustVolume},
    {BottomSide, TopSide, AdjustVolume, AdjustBrightness},
    {BottomSide, TopSide, AdjustVolume, AdjustVolume},
};
static const int presetCount = sizeof(presets) / sizeof(presets[0]);

static NSString *presetName(EdgePreset p) {
    return [NSString stringWithFormat:@"%@%@、%@%@", sideName(p.first), actionName(p.a), sideName(p.second),
                                      actionName(p.b)];
}
static EdgeLayout presetLayout(EdgePreset p) {
    EdgeLayout result = {.enabled = YES};
    result.actions[p.first] = p.a;
    result.actions[p.second] = p.b;
    return result;
}
static NSImage *symbolImage(NSString *name, CGFloat size, NSColor *color) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *config =
        [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    if (color)
        config = [config configurationByApplyingConfiguration:[NSImageSymbolConfiguration
                                                                  configurationWithPaletteColors:@[ color ]]];
    return [image imageWithSymbolConfiguration:config];
}
