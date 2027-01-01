// All editor and binding callbacks run on the main queue.
@interface MDXReviewTransport : NSObject<NSURLSessionTaskDelegate>
@end
@implementation MDXReviewTransport
- (void)URLSession:(NSURLSession*)s task:(NSURLSessionTask*)task willPerformHTTPRedirection:(NSHTTPURLResponse*)response newRequest:(NSURLRequest*)request completionHandler:(void (^)(NSURLRequest*))completion {
    completion(nil);
}
@end
static NSURLSession *mdx_review_session;
static const char *(*mdx_current_review)(void);
static void (*mdx_review_ack)(const char*,const char*,const char*);
static NSMutableDictionary *mdx_sources;
static NSMutableSet *mdx_inflight;
static NSUInteger mdx_review_generation;
static NSString *mdx_review_path(void){
    return [NSString stringWithUTF8String:mdx_current_review()];
}
static NSString *mdx_review_apply(NSMutableDictionary *result,NSString *link,BOOL automatic){
    NSString *name=[@"ShareReview." stringByAppendingString:link];
    NSString *binding=mdx_share_read(name)?:@"";
    result[@"binding"]=binding;
    result[@"link"]=link;
    result[@"automatic"]=@(automatic);
    NSString *json=[[[NSString alloc]initWithData:[NSJSONSerialization dataWithJSONObject:result options:0 error:nil] encoding:NSUTF8StringEncoding]autorelease];
    NSString *summary=[NSString stringWithUTF8String:mdx_sync_review(json.UTF8String)];
    if([summary hasPrefix:@"新增"]){
        NSString *path=mdx_review_path();
        if(binding.length==64 && path.length==64){
            binding=[NSString stringWithFormat:@"%@.%@",path,binding];
            [NSFileManager.defaultManager createFileAtPath:[mdx_share_home() stringByAppendingPathComponent:name] contents:[binding dataUsingEncoding:NSUTF8StringEncoding] attributes:@{NSFilePosixPermissions:@0600}];
        }
        for(NSDictionary *t in result[@"threads"]){
            if(!mdx_share_hex(t[@"id"]))continue;
            mdx_sources[t[@"id"]]=@{@"link":link,@"path":path,@"version":t[@"version"]?:@0,
                @"count":@([t[@"replies"] count]),@"closed":@([t[@"resolved"] length]>0)};
        }
    }
    return summary;
}
static void mdx_review_api(NSDictionary *body,void (^done)(NSInteger,NSMutableDictionary*)){
    NSString *token=mdx_device;
    NSUInteger epoch=mdx_account_epoch;
    if(!mdx_share_hex(token)){done(403,nil);return;}
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://share.markdocx.app/api"] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    req.HTTPMethod=@"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"mac" forHTTPHeaderField:@"X-MarkDocX"];
    [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    req.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[mdx_review_session dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSInteger status=error?0:[(NSHTTPURLResponse*)response statusCode];
        id result=data?[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil]:nil;
        if(epoch!=mdx_account_epoch||![result isKindOfClass:NSDictionary.class]||![token isEqual:mdx_device])done(0,nil);
        else done(status,result);
    }] resume];
}
static void mdx_review_pull(NSString *link,NSString *path){
    if([mdx_inflight containsObject:link])return;
    [mdx_inflight addObject:link];
    NSUInteger generation=mdx_review_generation;
    mdx_review_api(@{@"op":@"pull",@"id":link},^(NSInteger status,NSMutableDictionary *r){
        [mdx_inflight removeObject:link];
        if(status==200 && generation==mdx_review_generation && [path isEqual:mdx_review_path()] && ([r[@"threads"] count] || [r[@"votes"] count]))
            mdx_review_apply(r,link,YES);
    });
}
static void mdx_review_watch(const char *(*path)(void),const char *(*syncReview)(const char*),void (*ack)(const char*,const char*,const char*)){
    if(mdx_review_session)return;
    mdx_current_review=path;mdx_sync_review=syncReview;mdx_review_ack=ack;
    mdx_sources=[NSMutableDictionary new];mdx_inflight=[NSMutableSet new];
    mdx_review_session=[[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:[[[MDXReviewTransport alloc]init]autorelease] delegateQueue:NSOperationQueue.mainQueue] retain];
    [NSTimer scheduledTimerWithTimeInterval:15 repeats:YES block:^(NSTimer *timer){
        NSString *current=mdx_review_path();
        if(!current.length||!mdx_share_hex(mdx_device))return;
        NSString *prefix=[current stringByAppendingString:@"."];
        for(NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:mdx_share_home() error:nil]){
            if(![name hasPrefix:@"ShareReview."])continue;
            NSString *link=[name substringFromIndex:@"ShareReview.".length];
            if(mdx_share_hex(link)&&[mdx_share_read(name) hasPrefix:prefix])mdx_review_pull(link,current);
        }
    }];
}
static int mdx_review_send(const char *parent,const char *body,const char *request,int mode){
    NSString *key=[NSString stringWithUTF8String:parent],*text=[NSString stringWithUTF8String:body];
    NSDictionary *source=mdx_sources[key];
    NSString *link=source[@"link"],*path=source[@"path"];
    if(text.length>1500||!source||![path isEqual:mdx_review_path()]||[mdx_inflight containsObject:key])return 0;
    if(mode!=2 && [source[@"closed"] boolValue])return 0;
    NSAlert *alert=[[[NSAlert alloc]init]autorelease];
    alert.messageText=mode==0?@"发送在线回复？":mode==1?@"在线解决讨论？":@"在线重新打开讨论？";
    NSUInteger epoch=mdx_account_epoch;
    alert.informativeText=[NSString stringWithFormat:@"在线账号 · %@\n此操作对该分享的所有审阅人可见。",mdx_identity?:@"—"];
    [alert addButtonWithTitle:@"确认"];[alert addButtonWithTitle:@"取消"];
    if([alert runModal]!=NSAlertFirstButtonReturn)return 1;
    if(epoch!=mdx_account_epoch || ![path isEqual:mdx_review_path()])return 0;
    [mdx_inflight addObject:key];mdx_review_generation++;
    NSDictionary *job=@{@"op":mode?@"resolve":@"ownerReply",@"id":link,@"parent":key,@"text":text,
       @"version":source[@"version"],@"count":source[@"count"],@"closed":mode==1?@YES:@NO,@"request":[NSString stringWithUTF8String:request]};
    mdx_review_api(job,^(NSInteger status,NSMutableDictionary *r){
        if(epoch!=mdx_account_epoch)return;
        [mdx_inflight removeObject:key];mdx_review_generation++;
        if(status==200){
            if(!mode)mdx_review_ack(path.UTF8String,key.UTF8String,text.UTF8String);
        }else{
            NSAlert *warning=[[[NSAlert alloc]init]autorelease];
            warning.messageText=status==409?@"讨论已变化，请刷新后再操作":@"未确认同步成功，请检查网络、账号和分享权限";
            [warning runModal];
        }
        mdx_review_pull(link,path);
    });
    return 1;
}
