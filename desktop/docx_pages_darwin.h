#pragma once
#import <Cocoa/Cocoa.h>

static bool vmd_word_available(void) {
    return [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:@"com.microsoft.Word"] != nil;
}

static double vmd_word_now(void) { return NSProcessInfo.processInfo.systemUptime; }

// The script receives only an exporter-owned path and numeric bookmark IDs.
// Keep the export modal while Word paginates or macOS requests automation access.
static const char *vmd_word_pages(const char *source, const char *file, const char *ids, bool zh, double deadline) {
    if (vmd_word_now() >= deadline) return "timeout";

    NSString *path = [NSString stringWithUTF8String:file];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
    NSArray *args = @[@"-e", [NSString stringWithUTF8String:source], path, path.lastPathComponent];
    task.arguments = [args arrayByAddingObjectsFromArray:[[NSString stringWithUTF8String:ids] componentsSeparatedByString:@","]];
    task.standardInput = [NSFileHandle fileHandleWithNullDevice];
    task.standardError = [NSFileHandle fileHandleWithNullDevice];
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    if (![task launchAndReturnError:NULL]) return "";
    NSModalSession session = NULL;
    NSPanel *panel = nil;
    if (NSApp && NSApp.isRunning) {
        panel = [[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,385,100)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO] autorelease];
        panel.title = zh ? @"导出 Word 文档" : @"Export Word Document";
        NSTextField *label = [NSTextField labelWithString:zh ? @"正在使用 Microsoft Word 校准页码…" : @"Checking pagination in Microsoft Word…"];
        label.frame = NSMakeRect(18,58,350,22);
        [panel.contentView addSubview:label];
        NSButton *stop = [NSButton buttonWithTitle:zh ? @"停止校准" : @"Stop Checking"
            target:NSApp action:@selector(stopModal)];
        stop.frame = NSMakeRect(210,10,158,34);
        stop.keyEquivalent = @"\033";
        [panel.contentView addSubview:stop];
        [panel center];
        session = [NSApp beginModalSessionForWindow:panel];
    }
    const char *interrupted = NULL;
    while (task.running) {
        if (session && [NSApp runModalSession:session] != NSModalResponseContinue)
            interrupted = "cancelled";
        if (vmd_word_now() >= deadline) interrupted = "timeout";
        if (interrupted) {
            // This task is our osascript child, never Word.
            if (task.running) [task terminate];
            break;
        }
        [NSThread sleepForTimeInterval:0.025];
    }
    if (session) {
        [NSApp endModalSession:session];
        [panel orderOut:nil];
    }
    if (interrupted) return interrupted;
    if (task.running || task.terminationStatus != 0) return "failed";
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    return [[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] UTF8String];
}

// Transfer ownership to a bounded child, never wait on Word in the UI.
// All input is passed as separate arguments, including paths with spaces.
static bool vmd_word_cleanup(const char *worker, const char *source, const char *file) {
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSString *path = [NSString stringWithUTF8String:file];
    NSString *marker = [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"pending"];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/lockf"];
    task.arguments = @[@"-k", @"-s", @"-t", @"0", marker, @"/bin/sh", @"-c",
                       [NSString stringWithUTF8String:worker], @"mdx-cleanup",
                       path, [NSString stringWithUTF8String:source]];
    task.standardInput = task.standardOutput = task.standardError = [NSFileHandle fileHandleWithNullDevice];
    return [task launchAndReturnError:NULL];
}
