// Process-only fixtures. Never access the login Keychain or a real user profile.
#define MDX_ACCOUNT_TEST 1
#import "../online_share.h"
#include <assert.h>

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        assert(!mdx_valid_identity(@"bad/path"));
        assert(!mdx_valid_identity(NSNull.null));
        assert(mdx_valid_identity(@"原始管理员"));
        assert(mdx_valid_identity(@"36a9df275b"));
        assert(!mdx_share_hex(@"a"));
        [NSUserDefaults.standardUserDefaults registerDefaults:@{
            @"MDX.Profile.36a9df275b": @{@"name":@"采购组"},
            @"MDX.Profile.abcdef0123": @{@"name":@"Alice"}
        }];
        mdx_identity=@"36a9df275b";
        assert([mdx_display_name() isEqual:@"采购组"]);
        assert([@(mdx_initial()) isEqual:@"采"]);
        mdx_identity=@"abcdef0123";
        assert([mdx_display_name() isEqual:@"Alice"]);
        assert([@(mdx_initial()) isEqual:@"A"]);
        mdx_identity=nil;
        assert(!*mdx_account_name() && !*mdx_avatar_path());
        NSImage *image=mdx_account_thumbnail([NSURL fileURLWithPath:@(argv[1])]);
        assert(image);
        NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithData:mdx_avatar_png(image)];
        assert(rep.pixelsWide==160 && rep.pixelsHigh==160);
        assert([rep colorAtX:0 y:0].alphaComponent==0);
        assert([rep colorAtX:80 y:80].alphaComponent>0.95);
        puts("PASS isolated profiles, initials and circular thumbnail");
    }
}
