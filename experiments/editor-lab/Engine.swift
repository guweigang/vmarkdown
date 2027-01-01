import AppKit
#if SCI
let engineName = "Scintilla"
#else
import CodeEditSourceEditor
import CodeEditTextView
import CodeEditLanguages
let engineName = "CodeEdit"
#endif
final class Engine {
#if SCI
    let view = makeSci()
    var input:NSView { sciInput(view) }
    init(_ source:String,js:Bool,dark:Bool,wrap:Bool) {
        sciTheme(view,dark)
        sciWrap(view,wrap)
        sciLoad(view,source)
    }
    var text:String { sciText(view) }
    var position:Int { sciCaret(view) }
    func select(_ r:NSRange){ sciSelect(view,r) }
    func fold()->Int { sciFold(view) }
    func undo(){ sciUndo(view) }
    func theme(_ dark:Bool,_ wrap:Bool){sciTheme(view,dark);sciWrap(view,wrap)}
#else
    let editor:TextViewController
    var view:NSView { editor.view }
    var input:NSView { editor.textView }
    init(_ source:String,js:Bool,dark:Bool,wrap:Bool){
        let config=SourceEditorConfiguration(appearance:.init(theme:dark ? .labDark : .labLight,font:NSFont(name:"Menlo",size:15)!,wrapLines:wrap,tabWidth:2,bracketPairEmphasis:.bordered(color:.systemBlue)),behavior:.init(indentOption:.spaces(count:2)),peripherals:.init(showMinimap:false))
        editor=TextViewController(string:source,language:js ? .javascript : .typescript,configuration:config,cursorPositions:[])
        _ = editor.view
    }
    var text:String{editor.text}
    var position:Int{editor.textView.selectedRange().location}
    func select(_ r:NSRange){
        editor.textView.selectionManager.setSelectedRange(r)
        editor.textView.scrollSelectionToVisible()
    }
    func fold()->Int {editor.labFold()}
    func undo(){editor.textView.undoManager?.undo()}
    func theme(_ dark:Bool,_ wrap:Bool){
        var cfg=editor.configuration
        cfg.appearance.theme=dark ? .labDark : .labLight
        cfg.appearance.wrapLines=wrap
        editor.configuration=cfg
        DispatchQueue.main.async { [weak self] in self?.editor.labRefreshPairs() }
    }
#endif
    var client:NSTextInputClient { input as! NSTextInputClient }
    func insert(_ str:String){ client.insertText(str,replacementRange:NSRange(location:NSNotFound,length:0)) }
}
