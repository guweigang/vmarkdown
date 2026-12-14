#import <AppKit/AppKit.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <CoreMedia/CoreMedia.h>
#import <mach/mach_time.h>
#include <stdatomic.h>
#import <objc/runtime.h>

enum { VMDPerfMaxSamples = 120, VMDPerfCells = 10, VMDPerfCellPoints = 10 };
typedef struct {
    uint64_t queued, dispatched, handled, editorDrawn, markerDrawn, displayed, fullPreviewNs;
    double coalescedMs, afterHandleMs, untilDrawMs, untilFrameMs, captureLagMs;
    unsigned fullBuilds, frame, nativeLine;
} VMDPerfSample;

static uint64_t vmd_perf_now(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static uint64_t vmd_perf_frame_ns(uint64_t ticks) {
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    return (uint64_t)(((__uint128_t)ticks * timebase.numer) / timebase.denom);
}

static VMDPerfSample vmdPerfSamples[VMDPerfMaxSamples];
static int vmdPerfActive = -1;
static int vmdPerfDocumentBytes;
static int vmdPerfLastInput = -1;
static void *vmdPerfEditor;
static void (*vmdPerfEditorDraw)(NSView *, SEL, NSRect);

static void vmd_perf_editor_draw(NSView *view, SEL selector, NSRect rect) {
    vmdPerfEditorDraw(view, selector, rect);
    if ((__bridge void *)view == vmdPerfEditor && vmdPerfLastInput >= 0) {
        VMDPerfSample *sample = &vmdPerfSamples[vmdPerfLastInput];
        if (!sample->editorDrawn) sample->editorDrawn = vmd_perf_now();
    }
}

static void vmd_perf_observe_editor(void *editor) {
    vmdPerfEditor = editor;
    Class type = object_getClass((__bridge id)editor);
    SEL selector = @selector(drawRect:);
    Method method = class_getInstanceMethod(type, selector);
    vmdPerfEditorDraw = (void (*)(NSView *, SEL, NSRect))method_getImplementation(method);
    if (!class_addMethod(type, selector, (IMP)vmd_perf_editor_draw, method_getTypeEncoding(method))) {
        method_setImplementation(method, (IMP)vmd_perf_editor_draw);
    }
}
static atomic_uint vmdPerfCompleteFrames;
static atomic_uint vmdPerfDecodedFrames;
// Accessed only by the serial ScreenCaptureKit output queue.
static int vmdPerfLastSubmittedFrame = -1;

static uint64_t vmd_perf_begin_preview(int bytes) {
    if (vmdPerfActive < 0 || bytes < vmdPerfDocumentBytes) return 0;
    vmdPerfSamples[vmdPerfActive].fullBuilds++;
    return vmd_perf_now();
}

static void vmd_perf_use_native_line(void) {
    if (vmdPerfActive >= 0) vmdPerfSamples[vmdPerfActive].nativeLine = 1;
}

static void vmd_perf_end_preview(uint64_t start) {
    if (start && vmdPerfActive >= 0) vmdPerfSamples[vmdPerfActive].fullPreviewNs += vmd_perf_now() - start;
}

static NSEvent *vmd_perf_key_event(NSWindow *window, int index) {
    static const unsigned short codes[] = {0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6};
    int letter = index % 26;
    NSString *value = [NSString stringWithFormat:@"%c", 'a' + letter];
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:window.windowNumber context:nil characters:value
        charactersIgnoringModifiers:value isARepeat:NO keyCode:codes[letter]];
}

@interface VMDPerfMarker : NSView
@property(nonatomic, assign) unsigned sequence;
@end

@implementation VMDPerfMarker
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (void)drawRect:(NSRect)dirty {
    if (self.sequence > 0 && self.sequence <= VMDPerfMaxSamples) {
        VMDPerfSample *sample = &vmdPerfSamples[self.sequence - 1];
        if (!sample->markerDrawn) sample->markerDrawn = vmd_perf_now();
    }
    for (unsigned cell = 0; cell < VMDPerfCells; cell++) {
        NSColor *color = cell == 0 ? NSColor.magentaColor : cell == 1 ? NSColor.greenColor :
            (self.sequence & (1u << (cell - 2)) ? NSColor.whiteColor : NSColor.blackColor);
        [color setFill];
        NSRectFill(NSMakeRect(cell * VMDPerfCellPoints, 0, VMDPerfCellPoints, 12));
    }
}
@end

@interface VMDPerfObserver : NSObject <SCStreamOutput, SCStreamDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) SCStream *stream;
@property(nonatomic, strong) VMDPerfMarker *marker;
@property(nonatomic, strong) NSString *mode;
@property(nonatomic, strong) dispatch_queue_t captureQueue;
@property(nonatomic, strong) dispatch_queue_t inputQueue;
@property(nonatomic, assign) bool (*step)(int);
@property(nonatomic, assign) int samples;
@property(nonatomic, assign) int intervalMs;
@property(nonatomic, assign) int pointWidth;
@property(nonatomic, assign) int collected;
@property(nonatomic, assign) unsigned frameNumber;
@property(nonatomic, assign) BOOL started;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *pending;
- (void)performStep:(int)index nativeEvent:(NSEvent *)event application:(NSApplication *)application;
@end

static VMDPerfObserver *vmdPerf;
static void (*vmdPerfSendEvent)(NSApplication *, SEL, NSEvent *);

static void vmd_perf_send_event(NSApplication *application, SEL selector, NSEvent *event) {
    NSNumber *index = event.type == NSEventTypeKeyDown && event.windowNumber == vmdPerf.window.windowNumber
        ? vmdPerf.pending.firstObject : nil;
    if (index && event.characters.length == 1 &&
        [event.characters characterAtIndex:0] == 'a' + index.intValue % 26) {
        [vmdPerf.pending removeObjectAtIndex:0];
        [vmdPerf performStep:index.intValue nativeEvent:event application:application];
    } else {
        vmdPerfSendEvent(application, selector, event);
    }
}

@implementation VMDPerfObserver

- (void)fail:(NSString *)reason {
    fprintf(stderr, "Native benchmark: %s\n", reason.UTF8String);
    exit(1);
}

- (void)installMarker {
    self.pointWidth = (int)self.window.frame.size.width;
    self.marker = [[VMDPerfMarker alloc] initWithFrame:NSMakeRect(8, 8, VMDPerfCells * VMDPerfCellPoints, 12)];
    [self mark:0];
}

- (void)mark:(unsigned)sequence {
    NSView *content = self.window.contentView;
    if (self.marker.superview != content) {
        [content addSubview:self.marker positioned:NSWindowAbove relativeTo:nil];
    }
    self.marker.sequence = sequence;
    self.marker.needsDisplay = YES;
}

- (void)performStep:(int)i nativeEvent:(NSEvent *)event application:(NSApplication *)application {
    VMDPerfSample *sample = &vmdPerfSamples[i];
    sample->dispatched = vmd_perf_now();
    vmdPerfActive = i;
    vmdPerfLastInput = i;
    if (event) vmdPerfSendEvent(application, @selector(sendEvent:), event);
    sample->handled = vmd_perf_now();
    if (!self.step(i)) [self fail:[NSString stringWithFormat:@"event %d did not reach the expected editor state", i + 1]];
    vmdPerfActive = -1;
    [self mark:(unsigned)i + 1];
}

- (void)scheduleEvents {
    uint64_t interval = (uint64_t)self.intervalMs * 1000000;
    dispatch_time_t base = dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC);
    for (int i = 0; i < self.samples; i++) {
        dispatch_after(dispatch_time(base, (int64_t)(interval * i)), self.inputQueue, ^{
            uint64_t queued = vmd_perf_now();
            dispatch_async(dispatch_get_main_queue(), ^{
                vmdPerfSamples[i].queued = queued;
                if ([self.mode isEqualToString:@"open"]) {
                    [self performStep:i nativeEvent:nil application:NSApp];
                } else {
                    NSEvent *event = vmd_perf_key_event(self.window, i);
                    [self.pending addObject:@(i)];
                    [NSApp postEvent:event atStart:NO];
                }
            });
        });
    }
}

- (void)frame:(unsigned)sequence at:(uint64_t)displayed received:(uint64_t)received {
    if (!self.started) {
        if (!self.step(-1)) [self fail:@"editor was not ready after capture calibration"];
        self.started = YES;
        [self mark:0];
        [self scheduleEvents];
    }
    if (sequence <= self.collected || sequence > self.samples) return;
    if (displayed < vmdPerfSamples[sequence - 1].handled) return;
    VMDPerfSample latest = vmdPerfSamples[sequence - 1];
    uint64_t drawn = MAX(latest.editorDrawn, latest.markerDrawn);
    if (drawn < latest.handled || drawn > displayed || received < displayed)
        [self fail:[NSString stringWithFormat:@"frame timing out of order for input %u", sequence]];
    self.frameNumber++;
    while (self.collected < sequence) {
        VMDPerfSample *sample = &vmdPerfSamples[self.collected++];
        sample->displayed = displayed;
        sample->coalescedMs = (latest.handled - sample->handled) / 1e6;
        sample->afterHandleMs = (displayed - sample->handled) / 1e6;
        sample->untilDrawMs = (drawn - latest.handled) / 1e6;
        sample->untilFrameMs = (displayed - drawn) / 1e6;
        sample->captureLagMs = (received - displayed) / 1e6;
        sample->frame = self.frameNumber;
    }
    if (self.collected != self.samples) return;
    for (int i = 0; i < self.samples; i++) {
        VMDPerfSample s = vmdPerfSamples[i];
        printf("%s,%d,%.3f,%.3f,%.3f,%u,%u,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%u,%u\n", self.mode.UTF8String, i + 1,
            (s.dispatched - s.queued) / 1e6, (s.handled - s.dispatched) / 1e6,
            (s.displayed - s.queued) / 1e6, s.fullBuilds, s.frame, s.fullPreviewNs / 1e6,
            (s.queued - vmdPerfSamples[0].queued) / 1e6, s.afterHandleMs, s.coalescedMs,
            s.untilDrawMs, s.untilFrameMs, s.captureLagMs, s.editorDrawn != 0, s.nativeLine);
    }
    fflush(stdout);
    exit(0);
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    [self fail:[NSString stringWithFormat:@"capture ended (%@ %ld): %@", error.domain, (long)error.code, error.localizedDescription]];
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)buffer ofType:(SCStreamOutputType)type {
    uint64_t received = vmd_perf_now();
    NSArray *attachments = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(buffer, false);
    NSDictionary *meta = attachments.firstObject;
    if (type != SCStreamOutputTypeScreen || !meta[SCStreamFrameInfoStatus] ||
        [meta[SCStreamFrameInfoStatus] integerValue] != SCFrameStatusComplete) return;
    atomic_fetch_add(&vmdPerfCompleteFrames, 1);
    uint64_t ticks = [meta[SCStreamFrameInfoDisplayTime] unsignedLongLongValue];
    CVPixelBufferRef pixels = CMSampleBufferGetImageBuffer(buffer);
    if (!ticks || !pixels || CVPixelBufferGetPixelFormatType(pixels) != kCVPixelFormatType_32BGRA) return;
    if (CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) return;
    const uint8_t *data = CVPixelBufferGetBaseAddress(pixels);
    int width = (int)CVPixelBufferGetWidth(pixels);
    int height = (int)CVPixelBufferGetHeight(pixels);
    size_t stride = CVPixelBufferGetBytesPerRow(pixels);
    double cell = (double)VMDPerfCellPoints * width / self.pointWidth;
    int sequence = -1;
    // Search only the left edge of the owned window. The two saturated
    // locator cells distinguish the probe from text and cursor changes.
    for (int y = 0; y < height && sequence < 0; y += 3) {
        const uint8_t *line = data + y * stride;
        for (int x = 0; x < width / 5 && x + VMDPerfCells * cell < width; x++) {
            const uint8_t *first = line + x * 4;
            if (first[0] < 210 || first[1] > 65 || first[2] < 210) continue;
            if (x > 0 && first[-4] >= 210 && first[-3] <= 65 && first[-2] >= 210) continue;
            const uint8_t *second = line + (int)(x + 1.5 * cell) * 4;
            // The capture color space can raise the red channel of green.
            if (second[1] < 178 || second[1] - second[0] < 80 || second[1] - second[2] < 80) continue;
            int value = 0;
            for (int bit = 0; bit < 8; bit++) {
                const uint8_t *p = line + (int)(x + (bit + 2.5) * cell) * 4;
                if (p[0] > 210 && p[1] > 210 && p[2] > 210) value |= 1 << bit;
                else if (p[0] > 55 || p[1] > 55 || p[2] > 55) { value = -1; break; }
            }
            if (value >= 0) { sequence = value; break; }
        }
    }
    CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    if (sequence >= 0) {
        atomic_fetch_add(&vmdPerfDecodedFrames, 1);
        // A still-visible probe does not represent another input frame.
        if (vmdPerfLastSubmittedFrame == sequence) return;
        vmdPerfLastSubmittedFrame = sequence;
        uint64_t displayed = vmd_perf_frame_ns(ticks);
        dispatch_async(dispatch_get_main_queue(), ^{ [self frame:(unsigned)sequence at:displayed received:received]; });
    }
}
@end

static void vmd_perf_start(void *handle, const char *mode, int count, int intervalMs, int bytes, bool (*step)(int)) {
    if (count < 1 || count > VMDPerfMaxSamples) exit(2);
    vmdPerfDocumentBytes = bytes;
    vmdPerf = [VMDPerfObserver new];
    vmdPerf.window = handle;
    vmdPerf.mode = [NSString stringWithUTF8String:mode];
    vmdPerf.samples = count;
    vmdPerf.intervalMs = intervalMs;
    vmdPerf.step = step;
    vmdPerf.pending = [NSMutableArray array];
    Method method = class_getInstanceMethod([NSApp class], @selector(sendEvent:));
    vmdPerfSendEvent = (void (*)(NSApplication *, SEL, NSEvent *))method_setImplementation(method, (IMP)vmd_perf_send_event);
    vmdPerf.captureQueue = dispatch_queue_create("org.vmarkdown.perf.frames", DISPATCH_QUEUE_SERIAL);
    vmdPerf.inputQueue = dispatch_queue_create("org.vmarkdown.perf.input", DISPATCH_QUEUE_SERIAL);
    [vmdPerf.window makeKeyAndOrderFront:nil];
    [vmdPerf installMarker];
    [SCShareableContent getCurrentProcessShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SCWindow *target = nil;
            for (SCWindow *window in content.windows) {
                if (window.windowID == (CGWindowID)vmdPerf.window.windowNumber) { target = window; break; }
            }
            if (!target) [vmdPerf fail:[NSString stringWithFormat:@"select owned window (%@ %ld): %@", error.domain, (long)error.code, error.localizedDescription ?: @"window missing"]];
            SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:target];
            SCStreamConfiguration *config = [SCStreamConfiguration new];
            CGFloat scale = vmdPerf.window.backingScaleFactor;
            // The own-process shareable-content API redacts SCWindow.frame.
            NSRect frame = vmdPerf.window.frame;
            config.width = (size_t)(frame.size.width * scale) & ~(size_t)1;
            config.height = (size_t)(frame.size.height * scale) & ~(size_t)1;
            config.minimumFrameInterval = CMTimeMake(1, 120);
            config.pixelFormat = kCVPixelFormatType_32BGRA;
            config.showsCursor = NO;
            config.ignoreShadowsSingleWindow = YES;
            vmdPerf.stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:vmdPerf];
            NSError *streamError = nil;
            if (![vmdPerf.stream addStreamOutput:vmdPerf type:SCStreamOutputTypeScreen
                sampleHandlerQueue:vmdPerf.captureQueue error:&streamError])
                [vmdPerf fail:[NSString stringWithFormat:@"add stream output (%@ %ld): %@", streamError.domain, (long)streamError.code, streamError.localizedDescription]];
            [vmdPerf.stream startCaptureWithCompletionHandler:^(NSError *failure) {
                if (failure) [vmdPerf fail:[NSString stringWithFormat:@"start %zux%zu (%@ %ld): %@", config.width, config.height, failure.domain, (long)failure.code, failure.localizedDescription]];
                // An idle window may produce no initial complete frame.
                for (int pulse = 0; pulse < 12; pulse++) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, pulse * 100 * NSEC_PER_MSEC),
                        dispatch_get_main_queue(), ^{
                            if (!vmdPerf.started) [vmdPerf mark:254 + pulse % 2];
                        });
                }
            }];
        });
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!vmdPerf.started) [vmdPerf fail:[NSString stringWithFormat:@"capture calibration failed before timing any event (%u complete frames)",
            atomic_load(&vmdPerfCompleteFrames)]];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
        (getenv("VMD_PERF_SHORT_TIMEOUT") ? 12 : 60) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [vmdPerf fail:[NSString stringWithFormat:@"timed out: %d/%d samples, %u complete / %u decoded frames, scheduled=%d, first event handled=%d",
            vmdPerf.collected, vmdPerf.samples, atomic_load(&vmdPerfCompleteFrames),
            atomic_load(&vmdPerfDecodedFrames), vmdPerf.started, vmdPerfSamples[0].handled != 0]];
    });
}
