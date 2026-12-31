#pragma once
#import <AppKit/AppKit.h>

// Only the main thread touches the task table. The helper has no document path.
static NSMutableDictionary *mdxAgentJobs;
static BOOL mdx_agent_start(const char *key,const char *payload) {
    if (!mdxAgentJobs) mdxAgentJobs=[NSMutableDictionary new];
    if (mdxAgentJobs.count>=4) return NO;
    NSTask *task=[[[NSTask alloc] init] autorelease];
    task.executableURL=[NSBundle.mainBundle.executableURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"markdocx-ai"];
    task.standardError=NSFileHandle.fileHandleWithNullDevice;
    NSPipe *input=[NSPipe pipe], *output=[NSPipe pipe];
    task.standardInput=input;
    task.standardOutput=output;
    if (![task launchAndReturnError:NULL]) return NO;
    NSString *ticket=@(key);
    NSData *data=[@(payload) dataUsingEncoding:NSUTF8StringEncoding];
    mdxAgentJobs[ticket]=[NSMutableDictionary dictionaryWithDictionary:@{@"task":task,@"until":@(NSProcessInfo.processInfo.systemUptime+60)}];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool {
            @try { [input.fileHandleForWriting writeData:data]; } @catch (NSException *error) {}
            [input.fileHandleForWriting closeFile];
            NSMutableData *buffer=[NSMutableData data];
            NSString *answer=nil;
            NSUInteger total=0;
            for (;;) {
                NSData *chunk=[output.fileHandleForReading availableData];
                if (!chunk.length) break;
                total+=chunk.length;
                if (total>8*1024*1024) { answer=nil; [task terminate]; break; }
                [buffer appendData:chunk];
                const char *start=buffer.bytes,*end;
                while ((end=memchr(start,'\n',buffer.length))) {
                    NSUInteger length=end-start;
                    if (length>=65536) { [task terminate]; return; }
                    NSData *record=[buffer subdataWithRange:NSMakeRange(0,length)];
                    [buffer replaceBytesInRange:NSMakeRange(0,length+1) withBytes:NULL length:0];
                    start=buffer.bytes;
                    NSDictionary *json=[NSJSONSerialization JSONObjectWithData:record options:0 error:nil];
                    if (![json isKindOfClass:NSDictionary.class]) continue;
                    NSString *draft=json[@"draft"];
                    if ([draft isKindOfClass:NSString.class]) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            NSMutableDictionary *job=mdxAgentJobs[ticket];
                            if (job[@"task"]) job[@"draft"]=draft;
                        });
                    } else {
                        answer=[[[NSString alloc] initWithData:record encoding:NSUTF8StringEncoding] autorelease];
                    }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (mdxAgentJobs[ticket]) mdxAgentJobs[ticket]=@{@"answer":answer?:@""};
            });
        }
    });
    return YES;
}
static const char *mdx_agent_draft(const char *key) {
    return [mdxAgentJobs[@(key)][@"draft"] UTF8String] ?: "";
}
static void mdx_agent_stop(const char *key) {
    NSTask *task=mdxAgentJobs[@(key)][@"task"];
    [mdxAgentJobs removeObjectForKey:@(key)];
    if (task.running) [task terminate];
}
static const char *mdx_agent_take(const char *key) {
    NSDictionary *job=mdxAgentJobs[@(key)];
    if (job[@"answer"]) {
        NSString *answer=[[job[@"answer"] retain] autorelease];
        [mdxAgentJobs removeObjectForKey:@(key)];
        return answer.UTF8String;
    }
    if (job && NSProcessInfo.processInfo.systemUptime<[job[@"until"] doubleValue]) return NULL;
    mdx_agent_stop(key);
    return "";
}
static BOOL mdx_agent_enabled(void) {
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    return [d boolForKey:@"MDXChatModelEnabled"] && [d stringForKey:@"MDXLocalModelName"].length>0;
}
static int mdx_agent_port(void) {
    return (int)[NSUserDefaults.standardUserDefaults integerForKey:@"MDXLocalModelPort"] ?: 8080;
}
static const char *mdx_agent_model(void) {
    return [NSUserDefaults.standardUserDefaults stringForKey:@"MDXLocalModelName"].UTF8String ?: "";
}
#include "agent_chat.h"
