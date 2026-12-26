// Preferences from 2.8.x belong to the external pad. Use throwaway domains.
#define main dormantMain
#include "Guard.m"
#undef main

@interface CountingDefaults : NSUserDefaults
@property NSUInteger writes;
@end
@implementation CountingDefaults
- (void)setObject:(id)value forKey:(NSString *)key {
    self.writes++;
    [super setObject:value forKey:key];
}
@end

static void assertSame(PadOptions a, PadOptions b) {
    assert(a.enabled == b.enabled && a.motion == b.motion);
    assert(sameLayout(a.layout, b.layout));
    for (int i = 0; i < SideCount; i++)
        assert(a.width[i] == b.width[i]);
}
int main(void) {
    @autoreleasepool {
        NSString *suite = NSUUID.UUID.UUIDString;
        CountingDefaults *store = [[CountingDefaults alloc] initWithSuiteName:suite];
        NSDictionary *old = @{
            @"Enabled" : @NO,
            @"FilterMotion" : @YES,
            @"EdgeControls" : @YES,
            @"Margin0" : @20,
            @"Margin1" : @20,
            @"Margin2" : @0,
            @"Margin3" : @0,
            @"LeftAction" : @1,
            @"RightAction" : @2,
            @"TopAction" : @0,
            @"BottomAction" : @0
        };
        [store setPersistentDomain:old forName:suite];
        PadOptions external = readOptions(store, ExternalPad),
                   internalOptions = readOptions(store, BuiltInPad);
        assert(external.width[0] == 20 && external.width[1] == 20 && !external.width[2] &&
               !external.width[3]);
        assert(internalOptions.width[0] == 10 && internalOptions.width[1] == 10);
        assert(sameLayout(external.layout, internalOptions.layout));
        assert(!external.layout.single && external.layout.haptics && external.layout.enabled);
        assert(external.enabled && internalOptions.enabled && ![store boolForKey:@"Enabled"]);
        assert([[store persistentDomainForName:suite] isEqual:old]);
        for (int i = 0; i < 41; i++) {
            PadOptions p = internalOptions;
            p.enabled = i % 2;
            p.motion = i % 3 != 0;
            p.layout.enabled = i % 5 != 0;
            p.layout.haptics = i % 7 != 0;
            p.layout.single = i % 2 != 0;
            for (int j = 0; j < SideCount; j++) {
                p.width[j] = (i + j * 7) % 41;
                p.layout.actions[j] = (i + j) % ActionCount;
            }
            saveOptions(store, BuiltInPad, p);
            assertSame(p, readOptions(store, BuiltInPad));
            assertSame(external, readOptions(store, ExternalPad));
            assert(![store boolForKey:@"Enabled"]);
        }
        PadOptions inside = readOptions(store, BuiltInPad);
        store.writes = 0;
        saveOptions(store, BuiltInPad, inside);
        assert(store.writes == 0);
        inside.width[0] = 23;
        saveOptions(store, BuiltInPad, inside);
        assert(store.writes == 1);
        external.layout.single = YES;
        external.layout.haptics = NO;
        external.layout.enabled = NO;
        external.width[2] = 4;
        external.width[3] = 19;
        saveOptions(store, ExternalPad, external);
        NSUserDefaults *fresh = [[NSUserDefaults alloc] initWithSuiteName:suite];
        assertSame(inside, readOptions(fresh, BuiltInPad));
        assertSame(external, readOptions(fresh, ExternalPad));
        [fresh setInteger:88 forKey:@"Margin0"];
        [fresh setInteger:-900 forKey:@"Margin1"];
        [fresh setObject:@"invalid" forKey:@"Margin2"];
        [fresh setInteger:-1 forKey:@"LeftAction"];
        [fresh setInteger:ActionCount forKey:@"RightAction"];
        [fresh setObject:@[] forKey:@"TopAction"];
        PadOptions malformed = readOptions(fresh, ExternalPad);
        assert(malformed.width[0] == 40 && !malformed.width[1] && !malformed.width[2]);
        assert(!malformed.layout.actions[0] && !malformed.layout.actions[1] && !malformed.layout.actions[2]);
        assertSame(inside, readOptions(fresh, BuiltInPad));
        [fresh removePersistentDomainForName:suite];
        puts("PASS 2.8 migration, 41 independent profiles, relaunch, malformed preferences and global pause");
    }
    return 0;
}
