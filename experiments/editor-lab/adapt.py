from pathlib import Path as P
# CodeEdit: keep the displaced selection to restore it before inserting the commit.
tv=P('deps/CodeEditTextView/Sources/CodeEditTextView/TextView')
p=tv/'TextView.swift'
s=p.read_text()
if 'labReplacement' not in s:p.write_text(s.replace('open class TextView: NSView, NSTextContent {','open class TextView: NSView, NSTextContent {\n    var labReplacement: (NSRange, String)?'))
s=P('baseline/TextView+NSTextInput.swift').read_text().replace('        // Needs to insert text','''        if insertString.isEmpty { unmarkText(); return }
        // Needs to insert text''').replace('        if shouldInsert {','''        if shouldInsert {
            labReplacement = nil
            if selectionCopies.count == 1, let original = selectionCopies.first, original.length > 0,
               replacementRange.location == NSNotFound {
                labReplacement = (original,(self.string as NSString).substring(with:original))
            }''').replace('            replaceCharacters(in: layoutManager.markedTextManager.markedRanges, with: "")','''            let ranges = layoutManager.markedTextManager.markedRanges
            let saved = labReplacement
            labReplacement = nil
            if let (span,old) = saved, ranges.count == 1, ranges[0].location == span.location {
                replaceCharacters(in:ranges,with:old)
                selectionManager.setSelectedRange(span)
            } else {
                replaceCharacters(in:ranges,with:"")
            }''')
(tv/'TextView+NSTextInput.swift').write_text(s)
p='Controller/TextViewController+EmphasizeBracket.swift'
s=P('CE/Sources/CodeEditSourceEditor/'+p).read_text().replace('            if range.isEmpty,','''            var range = range
            if range.isEmpty, range.location < textView.textStorage.length,
               let next = textView.textStorage.substring(from:range),
               let ch = textView.textStorage.substring(from:NSRange(location:range.location,length:1)),
               "()[]{}".contains(ch) {
                range.location += 1
            }
            if range.isEmpty,'''.replace('               let next = textView.textStorage.substring(from:range),\n',''))
P('Sources/CodeEditSourceEditor/'+p).write_text(s)
# Scintilla: make the original selection deletion tentative until IME commits.
s=P('baseline/ScintillaView.mm').read_text().replace('NSRange mMarkedTextRange;', 'NSRange mMarkedTextRange;\n    NSRange labSelection;')
s=s.replace('mOwner.backend->InsertText(newText, CharacterSource::DirectInput);','''const BOOL group = newText.length > 1 || labSelection.length || [mOwner selectedRangePositions].length;
    if (group) [mOwner message:SCI_BEGINUNDOACTION];
    if (labSelection.length && replacementRange.location==NSNotFound)
        [mOwner message:SCI_SETSEL wParam:labSelection.location lParam:NSMaxRange(labSelection)];
    labSelection = NSMakeRange(0,0);
    mOwner.backend->InsertText(newText, CharacterSource::DirectInput);
    if (group) [mOwner message:SCI_ENDUNDOACTION];''')
s=s.replace('// Must perform deletion before entering composition mode or else','''labSelection = NSMakeRange(0,0);
        if (replacementRange.location == NSNotFound && [mOwner message:SCI_GETSELECTIONS]==1) {
            labSelection = [mOwner selectedRangePositions];
            if(labSelection.length) [mOwner message:SCI_SETEMPTYSELECTION wParam:labSelection.location];
        }
        // Must perform deletion before entering composition mode or else''').replace('mOwner.backend->CompositionStart();','''mOwner.backend->CompositionStart();
        if(labSelection.length) [mOwner message:SCI_DELETERANGE wParam:labSelection.location lParam:labSelection.length];''').replace('mOwner.backend->CompositionCommit();','''mOwner.backend->CompositionCommit();
        if(labSelection.length) [mOwner message:SCI_SETSEL wParam:labSelection.location lParam:NSMaxRange(labSelection)];
        labSelection = NSMakeRange(0,0);''',1).replace('- (void) unmarkText {','- (void) unmarkText {\n    labSelection = NSMakeRange(0,0);')
P('scintilla/cocoa/ScintillaView.mm').write_text(s)
p=P('Sources/CodeEditSourceEditor/Controller/TextViewController+EmphasizeBracket.swift')
s=p.read_text().replace('style: .outline(color: borderColor)','style: .outline(color: borderColor, fill: true)').replace('        textView.emphasisManager?.removeEmphases(for: EmphasisGroup.brackets)','        labPair.removeAll()\n        textView.emphasisManager?.removeEmphases(for: EmphasisGroup.brackets)').replace('scrollToRange: Bool = false) {','scrollToRange: Bool = false) {\n        labPair.append(location)')
p.write_text(s)
p=p.with_name('TextViewController.swift')
if 'var labPair' not in p.read_text():p.write_text(p.read_text().replace('public class TextViewController: NSViewController {','public class TextViewController: NSViewController {\n    public var labPair:[Int] = []'))
p=p.with_name('TextViewController+Lifecycle.swift')
p.write_text(p.read_text().replace('self?.emphasisManager?.removeEmphases(for: EmphasisGroup.brackets)','DispatchQueue.main.async { [weak self] in self?.emphasizeSelectionPairs() }'))
