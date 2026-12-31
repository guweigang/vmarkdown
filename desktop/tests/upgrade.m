#import "../upgrade_darwin.h"
#include <assert.h>
int main(void) {
    @autoreleasepool {
        NSString *domain = [@"app.markdocx.tests." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:domain];
        @try {
            [prefs setObject:@"english" forKey:@"DesktopLanguage"];
            NSDictionary *old = @{@"DesktopLanguage":@"chinese", @"DesktopAppearance":@"dark",
                @"DesktopRecentFiles":@"[\"/tmp/采购评估.md\"]", @"MDX.LastAccount":@"untouched"};
            mdx_import_v05(prefs, old);
            assert([[prefs stringForKey:@"DesktopLanguage"] isEqual:@"english"]);
            assert([[prefs stringForKey:@"DesktopAppearance"] isEqual:@"dark"]);
            assert([[prefs stringForKey:@"DesktopRecentFiles"] isEqual:old[@"DesktopRecentFiles"]]);
            assert(![prefs objectForKey:@"MDX.LastAccount"]);
            [prefs removeObjectForKey:@"DesktopRecentFiles"];
            mdx_import_v05(prefs, old);
            assert(![prefs objectForKey:@"DesktopRecentFiles"]);
            [prefs removePersistentDomainForName:domain];
            mdx_import_v05(prefs, @{@"DesktopLanguage":@42, @"DesktopRecentFiles":@"[\"relative.md\"]"});
            assert(![prefs objectForKey:@"DesktopLanguage"]);
            assert(![prefs objectForKey:@"DesktopRecentFiles"]);
            puts("PASS v0.5 import, new settings, cleared recents, account isolation and invalid paths");
        } @finally {
            [prefs removePersistentDomainForName:domain];
        }
    }
}
