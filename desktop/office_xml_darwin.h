#pragma once
#import <AppKit/AppKit.h>

// Bound each decompressed Office part before parsing. Never extract to disk.
static NSData *vmd_office_part(NSString *path,NSString *part) {
    NSTask *task=[[[NSTask alloc] init] autorelease];
    task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/unzip"];
    task.arguments=@[@"-p",path,part];
    task.standardInput=[NSFileHandle fileHandleWithNullDevice];
    task.standardError=[NSFileHandle fileHandleWithNullDevice];
    NSPipe *pipe=[NSPipe pipe];
    task.standardOutput=pipe;
    if (![task launchAndReturnError:NULL]) return nil;
    NSMutableData *xml=[NSMutableData data];
    while (1) {
        NSData *data=[pipe.fileHandleForReading readDataOfLength:65536];
        if (!data.length) break;
        if (xml.length+data.length>8388608) {
            [pipe.fileHandleForReading closeFile];
            [task terminate];
            [task waitUntilExit];
            return nil;
        }
        [xml appendData:data];
    }
    [task waitUntilExit];
    if (task.terminationStatus || !xml.length) return nil;
    return xml;
}

static NSXMLDocument *vmd_office_xml(NSString *path,NSString *part) {
    NSData *xml=vmd_office_part(path,part);
    if (!xml) return nil;
    NSString *text=[[[NSString alloc] initWithData:xml encoding:NSUTF8StringEncoding] autorelease];
    if (!text || [text containsString:@"<!"] || [text rangeOfString:@"\0"].location!=NSNotFound) return nil;
    return [[[NSXMLDocument alloc] initWithXMLString:text options:(NSXMLNodeLoadExternalEntitiesNever | ([part hasPrefix:@"word/"] ? NSXMLNodePreserveWhitespace : 0)) error:NULL] autorelease];
}

