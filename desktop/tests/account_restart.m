// Exercise the Mac session lifecycle in separate processes. Use only a disposable
// home, the test Keychain service and an ephemeral mock transport.
#define MDX_ACCOUNT_TEST 1
#import "../online_share.h"
#include <assert.h>
static NSString *mode;
static BOOL responded;
static NSString *fixtureToken(void){
    return [@"a" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
}
static NSDictionary *fixture(void){
    NSData *jpeg=mdx_photo_data(mdx_account_thumbnail([NSURL fileURLWithPath:@"assets/markdocx-128.png"]),NO);
    assert(jpeg.length>0 && jpeg.length<35980);
    return @{@"account":@"abcdef0123",@"profile":@{@"username":@"fixture",@"nickname":@"采购组",@"avatar":[@"data:image/jpeg;base64," stringByAppendingString:[jpeg base64EncodedStringWithOptions:0]],@"revision":fixtureToken()}};
}
@interface AccountMock : NSURLProtocol
@end
@implementation AccountMock
+(BOOL)canInitWithRequest:(NSURLRequest*)req {return YES;}
+(NSURLRequest*)canonicalRequestForRequest:(NSURLRequest*)req{return req;}
-(void)stopLoading{}
-(void)startLoading{
    responded=YES;
    assert([[self.request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:fixtureToken()]]);
    if([mode isEqual:@"offline"]){[self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];return;}
    NSHTTPURLResponse *resp=[[[NSHTTPURLResponse alloc]initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil]autorelease];
    [self.client URLProtocol:self didReceiveResponse:resp cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:[NSJSONSerialization dataWithJSONObject:fixture() options:0 error:nil]];
    [self.client URLProtocolDidFinishLoading:self];
}
@end
static void refresh(void){
    if(!mdx_account_ready)return;
    assert(!mdx_account_locked);
    if([mode isEqual:@"empty"]){
        assert(!mdx_device && !mdx_identity && !*mdx_avatar_path());
        puts("PASS signed out after restart");exit(0);
    }
    if(!responded || !mdx_device || (!mdx_account_offline && ![mdx_display_name() isEqual:@"采购组"]))return;
    if([mode isEqual:@"offline"]&&!mdx_account_offline)return;
    assert([mdx_device isEqual:fixtureToken()]);
    assert([mdx_identity isEqual:@"abcdef0123"]);
    assert([mdx_display_name() isEqual:@"采购组"] && *mdx_avatar_path());
    if([mode isEqual:@"clear"]){
        mode=@"clearing";
        assert(mdx_change_device(nil,nil,nil));
        assert(!mdx_device && !*mdx_avatar_path());
    }
    [NSUserDefaults.standardUserDefaults synchronize];
    puts("PASS restored isolated test account");exit(0);
}
int main(int argc,const char **argv){
 @autoreleasepool {
    assert(argc==3);
    mode=@(argv[1]);
    assert([mdx_share_home().stringByResolvingSymlinksInPath hasPrefix:[@(argv[2]) stringByResolvingSymlinksInPath]]);
    assert([mdx_account_service() hasPrefix:@"app.markdocx.test."]);
    NSString *folder=[@(argv[2]) stringByAppendingPathComponent:@"Library/Keychains"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path=[folder stringByAppendingPathComponent:@"login.keychain"];
    SecKeychainRef keychain=NULL;
    if([mode isEqual:@"seed"]){
        assert(SecKeychainCreate(path.fileSystemRepresentation,7,"fixture",false,NULL,&keychain)==errSecSuccess);
    }else assert(SecKeychainOpen(path.fileSystemRepresentation,&keychain)==errSecSuccess);
    SecKeychainStatus flags=0;
    OSStatus kc=SecKeychainGetStatus(keychain,&flags);
    if(!(flags & kSecUnlockStateStatus)){
        kc=SecKeychainUnlock(keychain,7,"fixture",true);
        if(kc){NSLog(@"test unlock: %d",kc);return 8;}
    }
    [NSApplication sharedApplication];
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.protocolClasses=@[AccountMock.class];
    mdx_review_session=[[NSURLSession sessionWithConfiguration:cfg delegate:nil delegateQueue:NSOperationQueue.mainQueue]retain];
    if([mode isEqual:@"seed"]){
        NSString *prior=nil;
        assert(mdx_read_key(&prior)==errSecItemNotFound);
        mdx_account_ready=YES;
        assert(mdx_change_device(fixtureToken(),@"abcdef0123",nil));
        assert(mdx_cache_profile(fixture()));
        assert(!mdx_cache_profile(fixture()));
        assert(*mdx_avatar_path());
        mdx_set_identity(@"0123456789");
        assert(!*mdx_avatar_path());
        mdx_set_identity(@"abcdef0123");
        [NSUserDefaults.standardUserDefaults synchronize];
        puts("PASS Keychain write and profile isolation");return 0;
    }
    mdx_start_account(refresh,NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(7);});
    [NSApp run];
 }
}
