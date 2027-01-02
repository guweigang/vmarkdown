#import <AppKit/AppKit.h>
#import "Bridge.h"

// Compare the empty footer strip after a partial final row. No keyboard events
// or global screen capture. Use the actual Studio adapter and Cocoa ruler.
int main(int argc, char **argv) {
 if(argc!=2)return 2;
 @autoreleasepool {
  [NSApplication sharedApplication];
  [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,480,360)
      styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
  NSView *root=window.contentView;
  NSView *host=[[NSView alloc] initWithFrame:NSMakeRect(12,41,456,319)];
  [root addSubview:host];
  NSTextField *label=[NSTextField labelWithString:@"TypeScript    UTF-8    7:29"];
  label.frame=NSMakeRect(14,11,300,18);
  [root addSubview:label];
  NSMutableString *source=[NSMutableString string];
  for(int i=0;i<200;i++)[source appendFormat:@"function cost%d() {\n  return %d; // 中文测试 long line for wrapping and horizontal scrolling\n}\n",i,i];
  int total=0, leaked=0;
  for(int dark=0;dark<2;dark++){
   window.appearance=[NSAppearance appearanceNamed:dark?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
   window.backgroundColor=dark?NSColor.blackColor:NSColor.whiteColor;
   for(int wrap=0;wrap<2;wrap++){
    mdx_mount((__bridge void*)host,source.UTF8String,dark,wrap,false,NULL);
    for(int i=0;i<24;i++) @autoreleasepool {
     host.frame=NSMakeRect(12,41,456-i%2*150,280+(i*7)%31);
     mdx_scroll(i*7,false);
     [root layoutSubtreeIfNeeded];
     [window displayIfNeeded];
     [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.012]];
     NSBitmapImageRep *b=[root bitmapImageRepForCachingDisplayInRect:root.bounds];
     [root cacheDisplayInRect:root.bounds toBitmapImageRep:b];
     CGFloat scale=b.pixelsHigh/root.bounds.size.height;
     int top=round((root.bounds.size.height-41)*scale);
     if(scale<1 || (i>0 && mdx_scroll(-1,false)<=0))return 3;
     // A missing ruler or blank capture must not count as successful clipping.
     NSUInteger gutter[8]={},outside[8]={};
     [b getPixel:gutter atX:16*scale y:top-30*scale];
     [b getPixel:outside atX:3 y:top-30*scale];
     if(!memcmp(gutter,outside,3*sizeof(NSUInteger)))return 4;
     if(i==0 && !wrap){
      mdx_select(4,0);
      if(!mdx_selfcheck(3))return 5;
      [root layoutSubtreeIfNeeded];
      [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
      NSBitmapImageRep *folded=[root bitmapImageRepForCachingDisplayInRect:root.bounds];
      [root cacheDisplayInRect:root.bounds toBitmapImageRep:folded];
      NSString *path=[NSString stringWithFormat:@"%s-%d-folded.png",argv[1],dark];
      [[folded representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
      if(!mdx_selfcheck(4) || strcmp(mdx_text(),source.UTF8String))return 6;
     }
     int bad=0;
     for(int y=top;y<top+10*scale;y++){
      NSUInteger ref[8]={};
      [b getPixel:ref atX:3 y:y];
      for(int x=13*scale;x<82*scale;x++){
       NSUInteger pixel[8]={};
       [b getPixel:pixel atX:x y:y];
       if(memcmp(pixel,ref,3*sizeof(NSUInteger)))bad++;
      }
     }
     if((bad && !leaked) || i==0 || i==13){
      NSString *name=[NSString stringWithFormat:@"%s-%d-%d-%d.png",argv[1],dark,wrap,i];
      [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:name atomically:YES];
     }
     if(bad)leaked++;
     total++;
    }
   }
  }
  printf("footer leaked %d / %d frames\n",leaked,total);
  return leaked?1:0;
 }
}
