import AppKit

extension Lab {
    func snap(_ name:String){
        guard let dir=qa else{return}
        let shot=Process()
        shot.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
        shot.arguments=["-x","-o","-l",String(window.windowNumber),dir+"/\(engineName)-\(name)-window.png"]
        if (try? shot.run()) != nil {shot.waitUntilExit()}
        let v=window.contentView!
        v.layoutSubtreeIfNeeded();window.displayIfNeeded()
        guard let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds) else{return}
        v.cacheDisplay(in:v.bounds,to:rep)
        try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:dir+"/\(engineName)-\(name).png"))
    }
    func test(){
        record("start \(engineName) key=\(window.isKeyWindow) first=\(window.firstResponder === editor.input)")
        let r=(editor.text as NSString).range(of:"(ctx: MarkDocX.Macro)")
        editor.select(NSRange(location:r.upperBound,length:0))
        later(0.4){
            self.snap("light")
            self.theme()
            let pair=(self.editor.text as NSString).range(of:"if (ctx.command === \"upper\") {")
            self.editor.select(NSRange(location:pair.upperBound,length:0))
            self.later(0.5){self.snap("dark");self.foldTest()}
        }
    }
    func foldTest(){
        let original=editor.text
        let start=(original as NSString).range(of:"if (ctx.command")
        editor.select(NSRange(location:start.location+2,length:0))
        let collapsed=editor.fold()
        later(0.4){ [self] in
            snap("fold")
            let expanded=editor.fold()
            record("fold \(collapsed) then \(expanded), intact=\(editor.text==original)")
            let at=(original as NSString).range(of:"ctx.command").location+4
            editor.select(NSRange(location:at,length:0))
            let begin=now()
            language.query(original,editor.position,false){list in
                record("macro completion ms=\(now()-begin) count=\(list.count) document=\(list.contains{$0.name=="document"})")
                guard let item=list.first(where:{$0.name=="document"}) else {self.imeTest();return}
                let row=NSMenuItem();row.representedObject=item
                self.choose(row)
                record("applied=\(self.editor.text.contains("ctx.document ==="))")
                self.editor.undo()
                record("undo=\(self.editor.text==original)")
                self.imeTest()
            }
        }
    }
    func imeTest(){
        let start="// 中文🙂 采购\n"
        load(start)
        let end=start.utf16.count-1
        editor.select(NSRange(location:end,length:0))
        let client=editor.client
        let auto=NSRange(location:NSNotFound,length:0)
        func mark(_ s:String){client.setMarkedText(s,selectedRange:NSRange(location:s.utf16.count,length:0),replacementRange:auto)}
        mark("b");mark("baojia")
        record("marked=\(client.hasMarkedText()) single=\(editor.text.contains("采购baojia"))")
        editor.insert("报价")
        record("commit=\(editor.text=="// 中文🙂 采购报价\n") imeClear=\(!client.hasMarkedText())")
        editor.undo()
        record("undoChinese=\(editor.text==start)")
        editor.select(NSRange(location:end,length:0))
        mark("ce");mark("")
        record("cancel=\(editor.text==start) clear=\(!client.hasMarkedText())")
        editor.select((editor.text as NSString).range(of:"采购"))
        mark("hetong");mark("")
        record("cancelSelection=\(editor.text==start) selected=\(editor.client.selectedRange().length)")
        if editor.text != start {load(start)}
        editor.select((editor.text as NSString).range(of:"采购"))
        let active=editor.client
        active.setMarkedText("hetong",selectedRange:NSRange(location:6,length:0),replacementRange:auto)
        editor.insert("合同")
        record("replace=\(editor.text=="// 中文🙂 合同\n")")
        editor.undo()
        record("undoReplace=\(editor.text==start)")
        load("function f(x) { return [x]; }")
        checkPairs(0)
    }
    func checkPairs(_ i:Int){
        if i==12 {scripts(1);return}
        let s=editor.text as NSString
        let pair=["()","{}","[]"][i/4]
        let ends=pair.map{ s.range(of:String($0)).location }
        let at=ends[(i/2)%2]+i%2
        editor.select(NSRange(location:at,length:0))
        later(0.09){[self] in
#if SCI
            let r=sciPair(editor.view)
            let actual=[r.location,r.upperBound]
#else
            let actual=editor.editor.labPair.sorted()
#endif
            record("pair \(pair) caret=\(at) both=\(actual==ends)")
            checkPairs(i+1)
        }
    }
    func scripts(_ n:Int){
        if n>=samples.count {bench(0);return}
        filename=samples[n];files.selectItem(at:n)
        let expected=source
        load(expected)
        later(0.5){[self] in
            record("file \(filename) intact=\(editor.text==expected)")
            let key=n==1 ? "context;" : n==2 ? "Math.round":""
            let r=(expected as NSString).range(of:key)
            if key.isEmpty || r.location==NSNotFound {scripts(n+1);return}
            var caret=r.location+key.prefix(while:{$0 != "."}).utf16.count+1
            if n==1{
                caret=r.location+7
                self.editor.select(NSRange(location:caret,length:0))
                self.editor.insert(".")
                caret+=1
            }
            editor.select(NSRange(location:caret,length:0))
            let t=now()
            language.query(editor.text,editor.position,false){items in
                record("completion \(self.filename) ms=\(now()-t) found=\(items.contains{ n==1 ? $0.name=="ast":key.hasSuffix("."+$0.name) })")
                self.scripts(n+1)
            }
        }
    }
    func bench(_ n:Int){
        if n==3 {record("DONE");exit(0)}
        filename=samples[0];files.selectItem(at:0)
        let text=String(repeating:source+"\n",count:[1,40,160][n])
        let t=now()
        load(text)
        holder.layoutSubtreeIfNeeded();window.displayIfNeeded()
        let loadTime=now()-t
        later(0.65){[self] in
            let pos=(text as NSString).range(of:"请先").location
            editor.select(NSRange(location:pos,length:0))
            var timings=[Double]()
            func edit(){
                let t=now()
                editor.insert("测")
                holder.layoutSubtreeIfNeeded();window.displayIfNeeded()
                timings.append(now()-t)
                if timings.count<32 {later(0.025,edit);return}
                let sorted=timings.sorted()
                record("bytes=\(text.utf8.count) load=\(loadTime) p50=\(sorted[15]) p95=\(sorted[30]) intact=\(editor.text==(text as NSString).replacingCharacters(in:NSRange(location:pos,length:0),with:String(repeating:"测",count:32)))")
                later(0.25){self.bench(n+1)}
            }
            edit()
        }
    }
}
