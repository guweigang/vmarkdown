import AppKit
import CodeEditTextView
extension TextViewController {
    // Expose the same fold as clicking the native CodeEdit ribbon.
    public func labFold() -> Int {
        guard let model = gutterView.foldingRibbon.model,
          let line = textView.layoutManager.textLineForOffset(textView.selectedRange().location),
          let fold = model.getCachedFoldAt(lineNumber: line.index),
          let first = textView.layoutManager.textLineForOffset(fold.range.lowerBound) else { return -1 }
        let layout = textView.layoutManager!
        if let item = layout.attachments.getAttachmentsStartingIn(NSRange(fold.range)).first(where: {
            $0.attachment is LineFoldPlaceholder && first.range.contains($0.range.location)
        }) {
            layout.attachments.remove(atOffset:item.range.location)
        } else {
            let view = LineFoldPlaceholder(delegate:model,fold:fold,charWidth:font.charWidth)
            layout.attachments.add(view,for:NSRange(fold.range))
        }
        model.foldCache.toggleCollapse(forFold:fold)
        textView.needsLayout = true
        gutterView.needsDisplay = true
        return fold.isCollapsed ? 0 : 1
    }
}
extension TextViewController {
    public func labRefreshPairs() { emphasizeSelectionPairs() }
}
