#import <AppKit/AppKit.h>
#ifdef __cplusplus
extern "C" {
#endif
NSView * _Nonnull makeSci(void);
NSView * _Nonnull sciInput(NSView * _Nonnull v);
void sciTheme(NSView * _Nonnull v,BOOL dark);
NSString * _Nonnull sciText(NSView * _Nonnull v);
void sciLoad(NSView * _Nonnull v,NSString * _Nonnull text);
void sciSelect(NSView * _Nonnull v, NSRange range);
NSInteger sciCaret(NSView * _Nonnull v);
NSInteger sciFold(NSView * _Nonnull v);
NSRange sciPair(NSView * _Nonnull v);
NSInteger sciMatch(NSView * _Nonnull v);
void sciWrap(NSView * _Nonnull v,BOOL wrap);
void sciUndo(NSView * _Nonnull v);

#ifdef __cplusplus
}
#endif
