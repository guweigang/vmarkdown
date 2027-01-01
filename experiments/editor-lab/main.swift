import AppKit
import Foundation
import Darwin

struct Item: Decodable {
    let name:String, kind:String, text:String, start:Int, length:Int
}
struct Suggestions: Decodable { let completions:[Item] }
struct Reply: Decodable { let result:String }
final class Language {
    let queue=DispatchQueue(label:"lab.language")
    var process:Process?
    let pipeIn=Pipe(),pipeOut=Pipe()
    func query(_ text:String,_ caret:Int,_ js:Bool, done:@escaping ([Item])->Void){
        queue.async { [self] in
            var items:[Item]=[]
            defer { let reply=items;DispatchQueue.main.async {done(reply)} }
            do {
                if process == nil {
                    let p=Process()
                    p.executableURL=Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("markdocx-script")
                    p.arguments=["language"];p.standardInput=pipeIn;p.standardOutput=pipeOut
                    try p.run();process=p
                }
                let json=try JSONSerialization.data(withJSONObject:["script":text,"caret":caret,"javascript":js])
                try pipeIn.fileHandleForWriting.write(contentsOf:json+Data([10]))
                var data=Data()
                while data.last != 10 && data.count<2000000 {
                    let next=pipeOut.fileHandleForReading.availableData
                    if next.isEmpty{return}; data.append(next)
                }
                let result=try JSONDecoder().decode(Reply.self,from:data)
                items=try JSONDecoder().decode(Suggestions.self,from:Data(result.result.utf8)).completions
            }catch{NSLog("Language service: %@",error.localizedDescription)}
        }
    }
}
func now()->Double{ProcessInfo.processInfo.systemUptime*1000}
let samples = ["文档宏.ts","链接工具.ts","阶梯折扣.ts","生成目录.js","链接工具.js"]
let qa=CommandLine.arguments.contains("--lab-qa") ? ProcessInfo.processInfo.environment["LAB_QA"] : nil
let launchStart=now()
func record(_ message:String){print(message);fflush(stdout)}
final class Lab:NSObject, NSApplicationDelegate,NSWindowDelegate {
    var window:NSWindow!
    let holder=NSView()
    let files=NSPopUpButton()
    let note=NSTextField(labelWithString:"")
    let size=NSTextField(labelWithString:"")
    let language=Language()
    var editor:Engine!
    var buffer=[String:String]()
    var filename=samples[0],dark=false,wrap=true
    var pending=0
    var source:String { (try? String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent(filename),encoding:.utf8)) ?? "" }
    func applicationDidFinishLaunching(_ notification:Notification){
        signal(SIGPIPE,SIG_IGN)
        dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        if qa != nil {dark=false}
        let menu=NSMenu()
        func group(_ title:String)->NSMenu{let m=NSMenu(title:title);let root=NSMenuItem();root.submenu=m;menu.addItem(root);return m}
        let app=group(engineName)
        app.addItem(withTitle:"退出 "+engineName,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=group("编辑")
        for (title,cmd,key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")]{
            edit.addItem(withTitle:title,action:Selector(cmd),keyEquivalent:key)
        }
        let tools=group("代码")
        for (title,cmd,key) in [("智能补全",#selector(complete),"j"),("切换折叠",#selector(fold),"l"),("自动折行",#selector(toggleWrap),"w".uppercased()),("切换外观",#selector(theme),"d"),("导出副本…",#selector(exportFile),"s")]{
            tools.addItem(withTitle:title,action:cmd,keyEquivalent:key).target=self
        }
        NSApp.mainMenu=menu
        window=NSWindow(contentRect:NSMakeRect(0,0,1040,680),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false; window.minSize=NSSize(width:830,height:440);window.delegate=self
        window.title="MarkDocX   ·   "+engineName+"   /   编辑器实验室"
        window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        let root=window.contentView!
        holder.clipsToBounds=true
        root.wantsLayer=true
        root.layer?.backgroundColor = NSColor(white:dark ? 0.14:0.97,alpha:1).cgColor
        files.addItems(withTitles:samples);files.target=self;files.action=#selector(changeFile)
        let top=NSStackView();top.spacing=10
        let badge=NSTextField(labelWithString:engineName)
        badge.font = .systemFont(ofSize:16,weight:.semibold); badge.textColor = .controlAccentColor
        top.addArrangedSubview(badge);top.addArrangedSubview(files);top.addArrangedSubview(NSView())
        for (label,symbol,action,hint) in [
            ("补全","text.cursor",#selector(complete),"⌘J · 获取当前光标处的 TypeScript 建议"),
            ("折叠","arrow.up.and.down.text.horizontal",#selector(fold),"⌘L · 折叠或展开当前代码块"),
            ("折行","return",#selector(toggleWrap),"⇧⌘W · 切换自动折行"),
            ("外观","circle.lefthalf.filled",#selector(theme),"⌘D · 切换深浅色"),
            ("重置","arrow.counterclockwise",#selector(reset),"还原当前示例"),
            ("导出","square.and.arrow.up",#selector(exportFile),"⌘S · 保存为新文件")]{
            let b=NSButton(title:label,target:self,action:action)
            b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            b.imagePosition = .imageLeading;b.bezelStyle = .rounded;b.toolTip=hint
            if label=="折行"{b.setButtonType(.toggle);b.state = .on}
            top.addArrangedSubview(b)
        }
        let bottom=NSStackView(views:[note,NSView(),size])
        note.textColor = .secondaryLabelColor;size.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize:12);size.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
        for v in [top,holder,bottom]{root.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        NSLayoutConstraint.activate([top.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:18),top.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-16),top.topAnchor.constraint(equalTo:root.topAnchor),top.heightAnchor.constraint(equalToConstant:54),holder.topAnchor.constraint(equalTo:top.bottomAnchor),holder.leadingAnchor.constraint(equalTo:root.leadingAnchor),holder.trailingAnchor.constraint(equalTo:root.trailingAnchor),holder.bottomAnchor.constraint(equalTo:bottom.topAnchor),bottom.bottomAnchor.constraint(equalTo:root.bottomAnchor),bottom.heightAnchor.constraint(equalToConstant:34),bottom.leadingAnchor.constraint(equalTo:top.leadingAnchor),bottom.trailingAnchor.constraint(equalTo:top.trailingAnchor)])
        window.center();window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        root.layoutSubtreeIfNeeded()
        load(source)
        if qa != nil {later(1.1){self.test()}}
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        if qa != nil{return .terminateNow}
        buffer[filename]=editor.text
        if buffer.contains(where:{key,value in value != (try? String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent(key),encoding:.utf8))}) && !confirm("退出会丢弃所有示例的临时修改。"){return .terminateCancel}
        return .terminateNow
    }
    func windowShouldClose(_ sender:NSWindow)->Bool{NSApp.terminate(nil);return false}
    func confirm(_ title:String)->Bool{let a=NSAlert();a.messageText=title;a.addButton(withTitle:"取消");a.addButton(withTitle:"丢弃修改");return a.runModal() == .alertSecondButtonReturn}
    func load(_ s:String){
        pending+=1
        window.makeFirstResponder(nil)
        editor?.view.removeFromSuperview()
        editor=Engine(s,js:filename.hasSuffix(".js"),dark:dark,wrap:wrap)
        editor.view.frame=holder.bounds;editor.view.autoresizingMask=[.width,.height]
        holder.addSubview(editor.view)
        window.makeFirstResponder(editor.input)
        editor.select(NSRange(location:0,length:0))
        note.stringValue="临时副本   ·   ⌘J 补全   ⌘L 折叠   ⌘S 导出   ·   不执行脚本"
        size.stringValue=(filename.hasSuffix(".js") ? "JavaScript":"TypeScript")+"   ·   UTF-8"
    }
    @objc func changeFile(){buffer[filename]=editor.text; filename=files.titleOfSelectedItem!;load(buffer[filename] ?? source)}
    @objc func reset(){if editor.text==source || confirm("还原当前示例并丢弃修改？"){load(source)}}
    @objc func exportFile(){
        let p=NSSavePanel();p.nameFieldStringValue="实验-"+filename
        if p.runModal() == .OK,let url=p.url {do{try editor.text.write(to:url,atomically:true,encoding:.utf8);note.stringValue="已导出 "+url.lastPathComponent}catch{note.stringValue=error.localizedDescription}}
    }
    @objc func fold(){let n=editor.fold();note.stringValue=n<0 ? "请将光标移至代码块的起始行":n==1 ? "已折叠 · 再按 ⌘L 展开":"已展开";window.makeFirstResponder(editor.input)}
    @objc func theme(){dark.toggle();window.contentView?.layer?.backgroundColor=NSColor(white:dark ? 0.14:0.97,alpha:1).cgColor;window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua);editor.theme(dark,wrap)}
    @objc func toggleWrap(){wrap.toggle();editor.theme(dark,wrap);note.stringValue=wrap ? "自动折行已开启":"自动折行已关闭"}
    @objc func complete(){
        if editor.client.hasMarkedText(){note.stringValue="请先完成中文选词";return}
        let s=editor.text, at=editor.position
        pending+=1;let ticket=pending
        note.stringValue="正在查询 MarkDocX 类型…"
        language.query(s,at,filename.hasSuffix(".js")){ [self] items in
            guard ticket==pending else{return}
            guard editor.text==s && editor.position==at && !editor.client.hasMarkedText() else{note.stringValue="光标已移动，请重新补全";return}
            note.stringValue=items.isEmpty ? "当前位置没有建议，试试在 ctx. 后按 ⌘J":"类型服务 · \(items.count) 个建议"
            guard !items.isEmpty else{return}
            let m=NSMenu()
            for item in items {
                let row=m.addItem(withTitle:item.name+"    ·    "+item.kind,action:#selector(choose(_:)),keyEquivalent:"")
                row.target=self;row.representedObject=item
            }
            let rect=editor.client.firstRect(forCharacterRange:NSRange(location:at,length:0),actualRange:nil)
            m.popUp(positioning:nil,at:rect.height<=0 ? NSEvent.mouseLocation : NSPoint(x:rect.minX,y:rect.minY),in:nil)
        }
    }
    @objc func choose(_ sender:NSMenuItem){
        guard let item=sender.representedObject as? Item else{return}
        editor.select(NSRange(location:item.start,length:item.length));editor.insert(item.text)
    }
    func later(_ seconds:Double,_ f:@escaping ()->Void){DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:f)}
}
let app=NSApplication.shared
let lab=Lab()
app.setActivationPolicy(.regular);app.delegate=lab
app.run()
