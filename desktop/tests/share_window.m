// Run with the path to the packaged share directory and a screenshot basename.
// A nonpersistent WKWebView and an in-memory bridge keep this test off the network.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
int main(int argc,char **argv) {
 @autoreleasepool {
  if(argc!=5)return 2;
  [NSApplication sharedApplication];
  NSString *mode=@(argv[3]);
  BOOL dark=atoi(argv[4])!=0;
  WKWebViewConfiguration *cfg=[WKWebViewConfiguration new];
  cfg.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
  NSString *fixture=[NSString stringWithFormat:
    @"window.mode='%@';window.mdxLocale=mode==='english'?'en':'zh-CN';"
    "window.addEventListener('error',e=>window.failure=e.message);"
    "const doc={version:1,missing:0,blocks:[{kind:'h1',text:'采购评估报告'},{kind:'table',rows:[['品名','金额'],['纸箱','1200']]}]};"
    "window.webkit={messageHandlers:{share:{postMessage:async m=>{"
    "if(m.op==='initial')return {loginOnly:mode==='qr',content:mode==='draft'?btoa(unescape(encodeURIComponent(JSON.stringify(doc)))):''};"
    "if(m.op==='copy'){window.copies=(window.copies||0)+1;window.copied=m.text;return mode!=='failure'};"
    "if(m.op==='confirm')return false;"
    "const b=m.body,account='1234567890',ok=data=>({status:200,data});"
    "if(b.op==='pair'){window.pair=b.challenge;return ok({})}if(b.op==='claim')return ok({pending:true});if(b.op==='status')return mode==='guest'?{status:403,data:{}}:ok({account,nickname:'采购组'});"
    "if(b.op==='list')return ok({account,rows:Array.from({length:22},(_,i)=>({title:'采购评估报告 · 第 '+(i+1)+' 版',id:String(i).padStart(64,'0'),revision:1,revoked:mode==='history',hasDiscussion:mode==='history',review:true,locked:true,expires:Date.UTC(2027,0,30)}))});"
    "if(b.op==='history')return ok({account,owner:true,threads:[{id:'t',author:'采购组',created:1798599300,text:'请核对报价',quote:'报价',replies:[{id:'r',author:'同事',text:'已核对',created:1798599400}]}]});"
    "if(b.op==='pull')return ok({summary:'已同步'});"
    "if(b.op==='create'||b.op==='update'){window.receipt=b;return ok({expires:Date.UTC(2027,0,30)})};"
    "throw Error('unexpected op')}}}};",mode];
  [cfg.userContentController addUserScript:[[WKUserScript alloc]initWithSource:fixture injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
  NSRect frame=[mode isEqual:@"qr"]?NSMakeRect(0,0,490,554):NSMakeRect(0,0,dark?460:780,dark?470:600);
  NSWindow *w=[[NSWindow alloc]initWithContentRect:frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  w.appearance=[NSAppearance appearanceNamed:dark?NSAppearanceNameDarkAqua:NSAppearanceNameAqua];
  WKWebView *web=[[WKWebView alloc]initWithFrame:frame configuration:cfg];
  w.contentView=web;
  [w setFrameOrigin:NSMakePoint(-5000,-5000)];
  [w orderBack:nil];
  NSURL *base=[NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
  [web loadFileURL:[base URLByAppendingPathComponent:@"index.html"] allowingReadAccessToURL:base];
  NSString *test=@"(()=>{if(window.failure)return 'error '+failure;"
    "const all=[...document.querySelectorAll('button')],btn=t=>all.filter(b=>b.innerText.trim()===t).at(-1);"
    "if(!document.querySelector('header button'))return '';"
    "if(document.documentElement.scrollWidth>innerWidth)return 'error overflow';"
    "if(mode==='qr')return window.pair&&document.body.innerText.includes(pair.slice(0,8))&&document.querySelector('svg title')?document.documentElement.scrollHeight<=innerHeight?'pass':'error height':'';if(mode==='guest')return document.querySelector('header button').title.includes('未登录')?'pass':'error guest';"
    "if(!document.querySelector('header button:last-child').title.includes('采购组'))return 'error profile';"
    "if(mode==='history'){if(document.body.innerText.includes('已核对'))return 'pass';btn('查看批注')?.click();return ''}"
    "if(mode==='edit'&&!window.receipt){(btn('权限')||btn('保存权限'))?.click();return ''}"
    "if(mode==='edit'&&(receipt.op!=='update'||receipt.revision!==1||!receipt.review||receipt.id!=='21'.padStart(64,'0')))return 'error permission';"
    "if(mode==='draft'&&!window.receipt){btn('创建分享链接')?.click();return ''}"
    "if(!window.clicked){const b=btn(mode==='english'?'Copy Link':window.receipt?'复制访问码':'复制链接');if(!b)return '';scrollTo(0,document.body.scrollHeight);window.y0=scrollY;window.w0=b.offsetWidth;window.clicked=b;b.click();return ''}"
    "if(!window.copied)return '';if(copied!==(window.receipt?receipt.code:'https://share.markdocx.app/#'+'21'.padStart(64,'0')))return 'error clipboard';"
    "if(clicked.innerText.trim()!==(mode==='failure'?'重试':mode==='english'?'Copied':'已复制'))return '';"
    "if(mode==='repeat'&&copies<3){clicked.click();return ''}"
    "if(scrollY!==y0||clicked.offsetWidth!==w0||clicked.getBoundingClientRect().top<50)return 'error shifted';return 'pass'})()";
  [NSTimer scheduledTimerWithTimeInterval:0.35 repeats:YES block:^(NSTimer *timer){
    [web evaluateJavaScript:test completionHandler:^(NSString *r,NSError *err){
      if(err){NSLog(@"%@",err);exit(3);}
      if(!r.length)return;
      [timer invalidate];
      [web takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *im,NSError *error){
        NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithData:im.TIFFRepresentation];
        NSData *png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if(![png writeToFile:[@(argv[2]) stringByAppendingString:@".png"] atomically:YES])exit(4);
        NSLog(@"%@ %@",mode,r);exit([r isEqual:@"pass"]?0:1);
      }];
    }];
  }];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{NSLog(@"Timeout %@",mode);exit(5);});
  [NSApp run];
 }
}
