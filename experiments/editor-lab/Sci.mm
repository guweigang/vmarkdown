#include <initializer_list>
#import "Sci.h"
#import "ScintillaView.h"
#include "ILexer.h"
#include "SciLexer.h"
#include "LexerModule.h"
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
@interface LabSci:ScintillaView<ScintillaNotificationProtocol>
@end
@implementation LabSci
-(void)notification:(SCNotification*)n{
 [super notification:n]; if (n->nmhdr.code==SCN_UPDATEUI && (n->updated&(SC_UPDATE_SELECTION|SC_UPDATE_CONTENT))){
    long i=sciMatch(self),j=i<0?-1:msg(self,SCI_BRACEMATCH,i);
    msg(self,SCI_BRACEHIGHLIGHT,j<0?-1:i,j);
 }
}
@end
void sciTheme(NSView *v,BOOL d){
 auto fg=[&](int s,long light,long dark){msg(v,SCI_STYLESETFORE,s,rgb(d?dark:light));};
 auto bg=[&](int s,long light,long dark){msg(v,SCI_STYLESETBACK,s,rgb(d?dark:light));};
 fg(STYLE_DEFAULT,0x202124,0xf3f3f6); bg(STYLE_DEFAULT,0xffffff,0x292a30);
 msg(v,SCI_STYLESETFONT,STYLE_DEFAULT,(intptr_t)"Menlo");
 msg(v,SCI_STYLESETSIZE,STYLE_DEFAULT,15);
 msg(v,SCI_STYLECLEARALL);
 msg(v,SCI_SETCARETFORE,rgb(d?0x82bfff:0x007aff));
 msg(v,SCI_SETSELBACK,1,rgb(d?0x415777:0xb4d7ff));
 fg(STYLE_LINENUMBER,0x868995,0x9da0ae);
 bg(STYLE_LINENUMBER,0xf7f7f9,0x24252b);
 fg(STYLE_BRACELIGHT,0xffffff,0x10131b);bg(STYLE_BRACELIGHT,0x005bcf,0x66bbff);
 for(int s:{SCE_C_COMMENT,SCE_C_COMMENTLINE,SCE_C_COMMENTDOC})fg(s,0x267507,0x8fa689);
 for(int s:{SCE_C_STRING,SCE_C_CHARACTER,SCE_C_STRINGRAW})fg(s,0xc41a16,0xff8980);
 fg(SCE_C_NUMBER,0x1c00cf,0xd0bf80);fg(SCE_C_WORD,0x9b2393,0xff7ab2);
 msg(v,SCI_STYLESETBOLD,SCE_C_WORD,1);
 for(int s=25;s<=31;s++){
  msg(v,SCI_MARKERDEFINE,s,(s==30||s==26)?SC_MARK_ARROWDOWN:(s==31||s==25)?SC_MARK_ARROW:SC_MARK_EMPTY);
  msg(v,SCI_MARKERSETBACK,s,rgb(0x898e9c));
 }
 msg(v,SCI_SETFOLDMARGINCOLOUR,1,rgb(d?0x292a30:0xffffff));
 msg(v,SCI_SETFOLDMARGINHICOLOUR,1,rgb(d?0x292a30:0xffffff));
}
NSView *makeSci(){
 LabSci *v=[[LabSci alloc]initWithFrame:NSMakeRect(0,0,980,600)];
 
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
