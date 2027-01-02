#include <initializer_list>
#import "Sci.h"
#import "Bridge.h"
#import <objc/runtime.h>
#import "ScintillaView.h"
#include "ILexer.h"
#include "SciLexer.h"
#include "LexerModule.h"
@protocol MDXCommittedInput <NSTextInputClient>
- (NSString *)mdxCommittedText;
@end
extern const Lexilla::LexerModule lmCPP;
static sptr_t msg(NSView *v,unsigned m,uptr_t a=0,sptr_t b=0){return [(ScintillaView*)v message:m wParam:a lParam:b];}
static long rgb(long c){return (c>>16)|(c&0xff00)|((c&255)<<16);}
NSInteger sciMatch(NSView *v){
 if(msg(v,SCI_GETSELECTIONSTART)!=msg(v,SCI_GETSELECTIONEND))return -1;
 long n=msg(v,SCI_GETCURRENTPOS);
 for(long i=n;i>=0 && i>=n-1;i--){
   int ch=msg(v,SCI_GETCHARAT,i);
   if(ch && strchr("(){}[]",ch) && msg(v,SCI_GETSTYLEAT,i)==SCE_C_OPERATOR) return i;
 }
 return -1;
}
@interface MDXStudioSci:ScintillaView<ScintillaNotificationProtocol>
@property BOOL darkMode, wrapping, scheduled, dirty, loading;
@property(copy) NSString *snapshot;
@property(copy) NSString *exportedText;
@property(copy) NSData *marks;
@property(assign) void (*changed)(bool);
@end
static __weak MDXStudioSci *active;
@implementation MDXStudioSci
-(void)notification:(SCNotification*)n{
 [super notification:n];
 if (self.loading) return;
 if (n->nmhdr.code==SCN_MODIFIED && (n->modificationType&(SC_MOD_INSERTTEXT|SC_MOD_DELETETEXT))) {
   self.dirty=YES;
   self.marks=nil;
 }
 if (self.changed && !self.scheduled && (self.dirty || (n->nmhdr.code==SCN_UPDATEUI && (n->updated & SC_UPDATE_SELECTION)))) {
   self.scheduled=YES;
   dispatch_async(dispatch_get_main_queue(), ^{
     self.scheduled=NO;
     if(self!=active || !self.window || [(id<NSTextInputClient>)self.content hasMarkedText])return;
     BOOL edited=self.dirty;
     self.dirty=NO;
     if(edited)self.snapshot=sciText(self);
     self.changed(edited);
   });
 } if (n->nmhdr.code==SCN_UPDATEUI && (n->updated&(SC_UPDATE_SELECTION|SC_UPDATE_CONTENT))){
    long i=sciMatch(self),j=i<0?-1:msg(self,SCI_BRACEMATCH,i);
    msg(self,SCI_BRACEHIGHLIGHT,j<0?-1:i,j);
 }
}
@end
// The fold margin owns its hit targets. Supply only a 2x, open chevron.
static void foldMarker(NSView *v, int marker, bool open, bool dark) {
 constexpr int size=24;
 unsigned char mask[size*size]={}, pixels[size*size*4]={};
 CGContextRef c=CGBitmapContextCreate(mask,size,size,8,size,nullptr,kCGImageAlphaOnly);
 if(!c) return;
 CGContextSetLineWidth(c,3);
 CGContextSetLineCap(c,kCGLineCapRound);
 CGContextSetLineJoin(c,kCGLineJoinRound);
 CGContextSetGrayStrokeColor(c,1,1);
 CGContextMoveToPoint(c,open?5:9,open?15:5);
 CGContextAddLineToPoint(c,open?12:16,open?8:12);
 CGContextAddLineToPoint(c,open?19:9,open?15:19);
 CGContextStrokePath(c);
 CGContextRelease(c);
 for(int i=0;i<size*size;i++){
  pixels[4*i]=dark?178:108;
  pixels[4*i+1]=dark?181:112;
  pixels[4*i+2]=dark?192:124;
  pixels[4*i+3]=mask[i];
 }
 msg(v,SCI_RGBAIMAGESETWIDTH,size);
 msg(v,SCI_RGBAIMAGESETHEIGHT,size);
 msg(v,SCI_RGBAIMAGESETSCALE,200);
 msg(v,SCI_MARKERDEFINERGBAIMAGE,marker,(intptr_t)pixels);
}
void sciTheme(NSView *v,BOOL d){
 auto fg=[&](int s,long light,long dark){msg(v,SCI_STYLESETFORE,s,rgb(d?dark:light));};
 auto bg=[&](int s,long light,long dark){msg(v,SCI_STYLESETBACK,s,rgb(d?dark:light));};
 fg(STYLE_DEFAULT,0x202124,0xf3f3f6); bg(STYLE_DEFAULT,0xffffff,0x292a30);
 msg(v,SCI_STYLESETFONT,STYLE_DEFAULT,(intptr_t)"Menlo");
 msg(v,SCI_STYLESETSIZE,STYLE_DEFAULT,15);
 msg(v,SCI_STYLECLEARALL);
 msg(v,SCI_SETCARETLINEVISIBLE,1);
 msg(v,SCI_SETCARETLINEBACK,rgb(d?0x32343d:0xf1f6fd));
 msg(v,SCI_SETCARETLINEBACKALPHA,SC_ALPHA_NOALPHA);
 msg(v,SCI_SETCARETFORE,rgb(d?0x82bfff:0x007aff));
 msg(v,SCI_SETSELBACK,1,rgb(d?0x415777:0xb4d7ff));
 fg(STYLE_LINENUMBER,0x868995,0x9da0ae);
 bg(STYLE_LINENUMBER,0xf7f7f9,0x24252b);
 fg(STYLE_BRACELIGHT,0xffffff,0x10131b);bg(STYLE_BRACELIGHT,0x005bcf,0x66bbff);
 for(int s:{SCE_C_COMMENT,SCE_C_COMMENTLINE,SCE_C_COMMENTDOC})fg(s,0x267507,0x8fa689);
 for(int s:{SCE_C_STRING,SCE_C_CHARACTER,SCE_C_STRINGRAW})fg(s,0xc41a16,0xff8980);
 fg(SCE_C_NUMBER,0x1c00cf,0xd0bf80);fg(SCE_C_WORD,0x9b2393,0xff7ab2);
 msg(v,SCI_STYLESETBOLD,SCE_C_WORD,1);
 for(int s:{SC_MARKNUM_FOLDEROPEN,SC_MARKNUM_FOLDEROPENMID}) foldMarker(v,s,true,d);
 for(int s:{SC_MARKNUM_FOLDER,SC_MARKNUM_FOLDEREND}) foldMarker(v,s,false,d);
 for(int s:{SC_MARKNUM_FOLDERMIDTAIL,SC_MARKNUM_FOLDERTAIL,SC_MARKNUM_FOLDERSUB})
  msg(v,SCI_MARKERDEFINE,s,SC_MARK_EMPTY);
 msg(v,SCI_SETFOLDMARGINCOLOUR,1,rgb(d?0x292a30:0xffffff));
 msg(v,SCI_SETFOLDMARGINHICOLOUR,1,rgb(d?0x292a30:0xffffff));
}
NSView *makeSci(){
 MDXStudioSci *v=[[MDXStudioSci alloc]initWithFrame:NSMakeRect(0,0,980,600)];
 // Cocoa's ruler paints complete rows even when the final row is only partly visible.
 v.clipsToBounds=YES;
 v.scrollView.verticalRulerView.clipsToBounds=YES;
 
 msg(v,SCI_SETCODEPAGE,SC_CP_UTF8);
 msg(v,SCI_SETILEXER,0,(intptr_t)lmCPP.Create());
 [v setLexerProperty:@"fold" value:@"1"];
 [v setLexerProperty:@"lexer.cpp.backquoted.strings" value:@"1"];
 msg(v,SCI_SETKEYWORDS,0,(intptr_t)"function const let var if else for of in do while try catch throw new class return true false type interface undefined null string number boolean switch case default async await void import export from this");
 msg(v,SCI_SETMARGINWIDTHN,0,50);msg(v,SCI_SETMARGINTYPEN,1,SC_MARGIN_SYMBOL);
 msg(v,SCI_SETMARGINMASKN,1,SC_MASK_FOLDERS);msg(v,SCI_SETMARGINWIDTHN,1,20);
 msg(v,SCI_SETMARGINSENSITIVEN,1,1);msg(v,SCI_SETAUTOMATICFOLD,7);
 msg(v,SCI_SETTABWIDTH,2);msg(v,SCI_SETUSETABS,0);msg(v,SCI_SETEXTRAASCENT,2);msg(v,SCI_SETEXTRADESCENT,2);
 return v;
}
NSView *sciInput(NSView *v){return [(ScintillaView*)v content];}
NSString *sciText(NSView *v){return [(ScintillaView*)v string]?:@"";}
void sciLoad(NSView *v,NSString *s){[(ScintillaView*)v setString:s];msg(v,SCI_EMPTYUNDOBUFFER);msg(v,SCI_COLOURISE,0,-1);}
void sciSelect(NSView *v,NSRange r){
 auto pos=[&](long i){return msg(v,SCI_POSITIONRELATIVECODEUNITS,0,i);};
 msg(v,SCI_SETSEL,pos(r.location),pos(NSMaxRange(r)));
}
NSInteger sciCaret(NSView *v){return msg(v,SCI_COUNTCODEUNITS,0,msg(v,SCI_GETCURRENTPOS));}
NSInteger sciFold(NSView *v){
 long line=msg(v,SCI_LINEFROMPOSITION,msg(v,SCI_GETCURRENTPOS));
 if(!(msg(v,SCI_GETFOLDLEVEL,line)&SC_FOLDLEVELHEADERFLAG))line=msg(v,SCI_GETFOLDPARENT,line);
 if(line<0)return -1;
 msg(v,SCI_TOGGLEFOLD,line);
 return msg(v,SCI_GETFOLDEXPANDED,line)?0:1;
}
void sciWrap(NSView *v,BOOL w){msg(v,SCI_SETWRAPMODE,w?SC_WRAP_WORD:SC_WRAP_NONE);}
void sciUndo(NSView *v){msg(v,SCI_UNDO);}
NSRange sciPair(NSView *v){
 long a=sciMatch(v), b=a<0?-1:msg(v,SCI_BRACEMATCH,a);
 if(b<0)return NSMakeRange(0,0);
 return NSMakeRange(msg(v,SCI_COUNTCODEUNITS,0,MIN(a,b)),msg(v,SCI_COUNTCODEUNITS,MIN(a,b),MAX(a,b)));
}

static long byteAt(int n){
 return n<=0?0:msg(active,SCI_POSITIONRELATIVECODEUNITS,0,n);
}
void *mdx_input(){return (__bridge void *)active.content;}
void *mdx_mount(void *ptr,const char *source,bool dark,bool wrap,bool locked,void *changed){
 NSView *host=(__bridge NSView*)ptr;
 static char key;
 MDXStudioSci *v=objc_getAssociatedObject(host,&key);
 BOOL fresh=!v;
 if(fresh){
   v=(MDXStudioSci*)makeSci();
#ifdef MDX_STUDIO_TEST
   static dispatch_once_t trace;
   dispatch_once(&trace,^{
     [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent*(NSEvent *e) {
       if (mdx_focused())fprintf(stderr,"Studio key injected=%d command=%d marked=%d repeat=%d\n",
          e.CGEvent && CGEventGetIntegerValueField(e.CGEvent,kCGEventSourceUserData)==0x4d445853,
          !!(e.modifierFlags&NSEventModifierFlagCommand),[(id<NSTextInputClient>)active.content hasMarkedText],e.isARepeat);
       return e;
     }];
   });
#endif
   objc_setAssociatedObject(host,&key,v,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
   v.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
   [v.content setAccessibilityLabel:@"Plugin Studio"];
 }
 active=v;
 v.loading=YES;
 if(v.superview!=host)[host addSubview:v];
 if(!NSEqualRects(v.frame,host.bounds))v.frame=host.bounds;
 if(fresh || v.darkMode!=dark){sciTheme(v,dark);v.darkMode=dark;}
 if(fresh || v.wrapping!=wrap){sciWrap(v,wrap);v.wrapping=wrap;}
 NSString *next=[NSString stringWithUTF8String:source];
 // Refreshing toolbars must never overwrite pending edits or preedit text.
 if((fresh || !v.dirty) && ![v.snapshot isEqual:next] && ![(id<NSTextInputClient>)v.content hasMarkedText]){
   if(fresh || ![sciText(v) isEqual:next]){
     msg(v,SCI_SETREADONLY,0); sciLoad(v,next);v.marks=nil;
   }
   v.snapshot=next;
 }
 if(msg(v,SCI_GETREADONLY)!=locked)msg(v,SCI_SETREADONLY,locked);
 v.changed=(void(*)(bool))changed;
 v.loading=NO;
 return mdx_input();
}
const char *mdx_text(){
 // Keep the backing string alive until the V caller has copied its UTF-8 bytes.
 MDXStudioSci *view=active;
 if(!view)return "";
 view.exportedText=[(id<MDXCommittedInput>)view.content mdxCommittedText];
 return view.exportedText.UTF8String;
}
bool mdx_focused(){return active && active.window.isKeyWindow && active.window.firstResponder==active.content;}
void mdx_focus(){[active.window makeFirstResponder:active.content];}
void mdx_select(int start,int length){
 if(start<0||length<0)return;
 long a=byteAt(start),b=byteAt(start+length);
 if(a>=0 && b>=a)msg(active,SCI_SETSEL,a,b);
}
int mdx_offset(bool length){
 long a=msg(active,SCI_GETSELECTIONSTART);
 return (int)msg(active,SCI_COUNTCODEUNITS,length?a:0,length?msg(active,SCI_GETSELECTIONEND):a);
}
void mdx_insert(const char *value){
 if(!active || msg(active,SCI_GETREADONLY) || [(id<NSTextInputClient>)active.content hasMarkedText])return;
 msg(active,SCI_BEGINUNDOACTION);
 msg(active,SCI_REPLACESEL,0,(intptr_t)value);
 msg(active,SCI_ENDUNDOACTION);
}
bool mdx_history(bool redo,bool execute){
 if(!mdx_focused() || [(id<NSTextInputClient>)active.content hasMarkedText] || msg(active,SCI_GETREADONLY))return false;
 if(!msg(active,redo?SCI_CANREDO:SCI_CANUNDO))return false;
 if(execute)msg(active,redo?SCI_REDO:SCI_UNDO);
 return true;
}
void mdx_expand(){msg(active,SCI_FOLDALL,SC_FOLDACTION_EXPAND);}
void mdx_reset(){msg(active,SCI_EMPTYUNDOBUFFER); mdx_select(0,0);}
void mdx_reveal(int start,int length){
 long a=byteAt(start),b=byteAt(start+length);
 if(a<0||b<a)return;
 msg(active,SCI_ENSUREVISIBLE,msg(active,SCI_LINEFROMPOSITION,a));
 msg(active,SCI_SCROLLRANGE,b,a);
}
void mdx_set(const char *source){
 if(!active || msg(active,SCI_GETREADONLY) || [(id<NSTextInputClient>)active.content hasMarkedText])return;
 sciLoad(active,[NSString stringWithUTF8String:source]);
}
int mdx_scroll(int target,bool horizontal){
 if(horizontal){
   if(target>=0)msg(active,SCI_SETXOFFSET,target);
   return (int)msg(active,SCI_GETXOFFSET);
 }
 if(target>=0)msg(active,SCI_SETFIRSTVISIBLELINE,target);
 return (int)msg(active,SCI_GETFIRSTVISIBLELINE);
}
void mdx_marks(const int *values,int size){
 NSData *key=[NSData dataWithBytes:values length:size*sizeof(int)];
 if([active.marks isEqual:key])return;
 active.marks=key;
 for(int i=0;i<3;i++){
   msg(active,SCI_SETINDICATORCURRENT,8+i);
   msg(active,SCI_INDICATORCLEARRANGE,0,msg(active,SCI_GETLENGTH));
   msg(active,SCI_INDICSETSTYLE,8+i,i?INDIC_ROUNDBOX:INDIC_SQUIGGLE);
   msg(active,SCI_INDICSETFORE,8+i,rgb(i==0?0xff453a:i==1?0xffcc00:0xff8800));
   msg(active,SCI_INDICSETUNDER,8+i,1);
 }
 for(int i=0;i+2<size;i+=3){
   long a=byteAt(values[i]),b=byteAt(values[i]+values[i+1]);
   if(a<0||b<=a)continue;
   msg(active,SCI_SETINDICATORCURRENT,8+values[i+2]);msg(active,SCI_INDICATORFILLRANGE,a,b-a);
 }
}
#ifdef MDX_STUDIO_TEST
bool mdx_selfcheck(int op){
 if(!active || !active.window || !active.superview || active.bounds.size.width<160)return false;
 if(op==0)return true;
 if(op==1){msg(active,SCI_UNDO);return true;}
 if(op==2){msg(active,SCI_REDO);return true;}
 if(op==3)return sciFold(active)==1;
 if(op==4)return sciFold(active)==0;
 if(op==5)return sciPair(active).length>0;
 if(op==8){
   if(!mdx_focused())return false;
   NSWindow *window=active.window;
   if(![window makeFirstResponder:nil])return false;
   BOOL clean=![(id<NSTextInputClient>)active.content hasMarkedText];
   mdx_focus();
   return clean && mdx_focused();
 }
 if(op==9 || op==10){
   id<NSTextInputClient> client=(id<NSTextInputClient>)active.content;
   NSRange r=client.selectedRange;
   NSString *before=sciText(active);
   [client setMarkedText:@"b" selectedRange:NSMakeRange(1,0) replacementRange:r];
   [client setMarkedText:@"baojia" selectedRange:NSMakeRange(6,0) replacementRange:client.markedRange];
   if(![before isEqual:[NSString stringWithUTF8String:mdx_text()]])return false;
   if(op==9)return mdx_selfcheck(8) && [before isEqual:sciText(active)] && NSEqualRanges(client.selectedRange,r);
   [client insertText:@"报价" replacementRange:client.markedRange];
   return [sciText(active) isEqual:[before stringByReplacingCharactersInRange:r withString:@"报价"]];
 }
 if(op==6 || op==7){
   id<NSTextInputClient> client=(id<NSTextInputClient>)active.content;
   const NSRange autoRange=NSMakeRange(NSNotFound,0);
   [client setMarkedText:@"baojia" selectedRange:NSMakeRange(6,0) replacementRange:autoRange];
   if(!client.hasMarkedText)return false;
   if(op==6)[client setMarkedText:@"" selectedRange:NSMakeRange(0,0) replacementRange:autoRange];
   else [client insertText:@"报价" replacementRange:autoRange];
   return !client.hasMarkedText;
 }
 return false;
}
#endif

#ifdef MDX_STUDIO_TEST
// Send only to this test process. Never type into the user's foreground app.
extern "C" bool mdx_test_key(int code) {
 if (!mdx_focused() || !NSApp.active || NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier!=getpid())return false;
 for(bool down:{true,false}){
   CGEventRef event=CGEventCreateKeyboardEvent(NULL,code,down);
   CGEventSetFlags(event,0);
   CGEventSetIntegerValueField(event,kCGEventSourceUserData,0x4d445853);
   CGEventPostToPid(getpid(),event);
   CFRelease(event);
 }
 return true;
}
#endif
