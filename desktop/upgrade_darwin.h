#pragma once
#import <Foundation/Foundation.h>

// The 0.5 application used a different bundle identifier. Keep this a
// one-way, allowlisted import. Never copy credentials or write to the old domain.
static void mdx_import_v05(NSUserDefaults *defaults, NSDictionary *old) {
    if ([defaults boolForKey:@"MDX.ImportedV05"]) return;
    for (NSString *key in @[@"DesktopAppearance", @"DesktopLanguage", @"DesktopRecentFiles"]) {
        NSString *value = old[key];
        if (![value isKindOfClass:NSString.class] || [defaults objectForKey:key]) continue;
        if ([key isEqual:@"DesktopAppearance"] && ![@[@"light",@"dark",@"system"] containsObject:value]) continue;
        if ([key isEqual:@"DesktopLanguage"] && ![@[@"english",@"chinese",@"system"] containsObject:value]) continue;
        if ([key isEqual:@"DesktopRecentFiles"]) {
            if (value.length > 262144) continue;
            id files = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if (![files isKindOfClass:NSArray.class]) continue;
            BOOL valid = YES;
            for (id file in files) {
                if (![file isKindOfClass:NSString.class] || ![file isAbsolutePath]) { valid = NO; break; }
            }
            if (!valid) continue;
        }
        [defaults setObject:value forKey:key];
    }
    [defaults setBool:YES forKey:@"MDX.ImportedV05"];
}
static void mdx_upgrade_preferences(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"app.markdocx.desktop"]) return;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (![defaults boolForKey:@"MDX.ImportedV05"])
            mdx_import_v05(defaults, [defaults persistentDomainForName:@"org.vmarkdown.prototype"]);
    }
}
