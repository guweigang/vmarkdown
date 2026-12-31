#pragma once
#import <Security/Security.h>

// All session changes are serialized on the main queue. Only the initial
// Keychain lookup runs off that queue, before any online action is enabled.
static NSString *mdx_device, *mdx_identity;
static BOOL mdx_account_ready, mdx_account_locked, mdx_account_offline;
static NSUInteger mdx_account_epoch;
static void (*mdx_account_update)(void);
static void mdx_identity_changed(NSWindow *keep);
static NSString *mdx_account_service(void) {
#ifdef MDX_ACCOUNT_TEST
    return @"app.markdocx.test.account.release060";
#else
    return @"app.markdocx.desktop.share";
#endif
}
static NSDictionary *mdx_key_query(void) {
    return @{(id)kSecClass:(id)kSecClassGenericPassword,
        (id)kSecAttrService:mdx_account_service(), (id)kSecAttrAccount:@"share.markdocx.app"};
}
static OSStatus mdx_read_key(NSString **value) {
    NSMutableDictionary *query=[NSMutableDictionary dictionaryWithDictionary:mdx_key_query()];
    query[(id)kSecReturnData]=@YES;
    CFTypeRef data=NULL;
    OSStatus status=SecItemCopyMatching((CFDictionaryRef)query,&data);
    if(status==errSecSuccess){
        *value=[[[NSString alloc] initWithData:(NSData *)data encoding:NSUTF8StringEncoding] autorelease];
        CFRelease(data);
        if(!mdx_share_hex(*value))return errSecDecode;
    }
    return status;
}
static BOOL mdx_store_key(NSString *key) {
    NSDictionary *query=mdx_key_query();
    if(!key){
        OSStatus status=SecItemDelete((CFDictionaryRef)query);
        return status==errSecSuccess||status==errSecItemNotFound;
    }
    if(!mdx_share_hex(key))return NO;
    NSDictionary *value=@{(id)kSecValueData:[key dataUsingEncoding:NSUTF8StringEncoding]};
    OSStatus status=SecItemUpdate((CFDictionaryRef)query,(CFDictionaryRef)value);
    if(status==errSecItemNotFound){
        // Do not open the system keychain creation dialog inside a pairing callback.
        SecKeychainRef login=NULL;
        if(SecKeychainCopyDefault(&login)!=errSecSuccess || !login)return NO;
        CFRelease(login);
        NSMutableDictionary *item=[NSMutableDictionary dictionaryWithDictionary:query];
        [item addEntriesFromDictionary:value];
        item[(id)kSecAttrAccessible]=(id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
        status=SecItemAdd((CFDictionaryRef)item,NULL);
    }
    NSString *check=nil;
    return status==errSecSuccess && mdx_read_key(&check)==errSecSuccess && [key isEqual:check];
}
static NSString *mdx_old_device(void) {
    return [mdx_share_home() stringByAppendingPathComponent:@"Share.device"];
}
static BOOL mdx_remove_old_device(void) {
    return unlink(mdx_old_device().fileSystemRepresentation)==0 || errno==ENOENT;
}
static BOOL mdx_valid_identity(id name) {
    if(![name isKindOfClass:NSString.class])return NO;
    return [name isEqual:@"原始管理员"] || ([(NSString *)name length]==10 &&
        [name rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location==NSNotFound);
}
static void mdx_set_identity(NSString *name) {
    if(name && !mdx_valid_identity(name))return;
    [mdx_identity release]; mdx_identity=[name copy];
    if(name)[NSUserDefaults.standardUserDefaults setObject:name forKey:@"MDX.LastAccount"];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:@"MDX.LastAccount"];
}
static BOOL mdx_change_device(NSString *key,NSString *name,NSWindow *keep) {
    if(!mdx_account_ready || mdx_account_locked || (key && !mdx_valid_identity(name)))return NO;
    if(!mdx_remove_old_device() || !mdx_store_key(key))return NO;
    [mdx_device release];mdx_device=[key copy];
    mdx_set_identity(name);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"MDX.PairedBefore"];
    mdx_account_offline=NO;
    mdx_identity_changed(keep);
    return YES;
}
static NSString *mdx_profile_key(void) {
    return [@"MDX.Profile." stringByAppendingString:mdx_identity?:@""];
}
static NSString *mdx_cloud_key(void) {
    return [@"MDX.CloudProfile." stringByAppendingString:mdx_identity?:@""];
}
static NSDictionary *mdx_profile(void) {
    if(!mdx_identity)return nil;
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:mdx_cloud_key()] ?:
           [NSUserDefaults.standardUserDefaults dictionaryForKey:mdx_profile_key()];
}
static const char *mdx_account_name(void) {
    return [(mdx_profile()[@"name"]?:mdx_identity?:@"") UTF8String];
}
static const char *mdx_avatar_path(void) {
    NSString *file=mdx_profile()[@"image"];
    if(!file.length || ![file isEqual:file.lastPathComponent])return "";
    NSString *path=[mdx_share_home() stringByAppendingPathComponent:file];
    return [NSFileManager.defaultManager fileExistsAtPath:path]?path.UTF8String:"";
}
