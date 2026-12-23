(() => {
    // TypeScript uses a collator to order suggestions. Bare QuickJS does not
    // supply one, so use a deterministic sort in this compiler-only context.
    globalThis.Intl ??= {};
    Intl.Collator ??= class {
        compare(a, b) { return a < b ? -1 : a > b ? 1 : 0; }
    };

    const files = JSON.parse(__vmd_type_libraries);
    let file = '/plugin.ts';
    const options = {
        strict: true,
        allowJs: true,
        noEmit: true,
        target: ts.ScriptTarget.ESNext,
        module: ts.ModuleKind.None,
        types: [],
    };
    let source = '';
    let version = 0;
    let diagnostics = [];
    const normalize = (name) => name.startsWith('/') ? name : '/' + name;
    const read = (name) => {
        const path = normalize(name);
        return path === file ? source : files[path];
    };
    const service = ts.createLanguageService({
        getCompilationSettings: () => options,
        getScriptFileNames: () => [file, '/vmarkdown.d.ts'],
        getScriptVersion: (name) => name === file ? String(version) : '0',
        getScriptSnapshot: (name) => {
            const text = read(name);
            return typeof text === 'string' ? ts.ScriptSnapshot.fromString(text) : undefined;
        },
        getCurrentDirectory: () => '/',
        getDefaultLibFileName: () => '/lib.esnext.d.ts',
        fileExists: (name) => typeof read(name) === 'string',
        readFile: read,
        directoryExists: (name) => name === '/',
        useCaseSensitiveFileNames: () => true,
    });

    globalThis.__vmd_language_request = (request) => {
        const nextFile = request.javascript ? '/plugin.js' : '/plugin.ts';
        if (source !== request.script || file !== nextFile || version === 0) {
            file = nextFile;
            source = request.script;
            version++;
            diagnostics = [...service.getSyntacticDiagnostics(file), ...service.getSemanticDiagnostics(file)]
                .filter((item) => item.category === ts.DiagnosticCategory.Error && item.start !== undefined)
                .sort((a, b) => a.start - b.start)
                .slice(0, 30)
                .map((item) => {
                    const position = item.file.getLineAndCharacterOfPosition(item.start);
                    return {
                        start: item.start,
                        length: item.length ?? 0,
                        line: position.line + 1,
                        column: position.character + 1,
                        code: item.code,
                        message: ts.flattenDiagnosticMessageText(item.messageText, '\n').slice(0, 400),
                    };
                });
        }

        if (request.inspect) {
            const symbol = service.getQuickInfoAtPosition(file, request.caret);
            const info = symbol ? [symbol.displayParts, symbol.documentation]
                .map(parts => ts.displayPartsToString(parts)).filter(Boolean).join('\n').slice(0, 1200) : '';
            return JSON.stringify({ diagnostics, info });
        }
        if (request.format) {
            const edits = service.getFormattingEditsForDocument(file, {
                indentSize: 2, tabSize: 2, convertTabsToSpaces: true,
                newLineCharacter: source.includes('\r\n') ? '\r\n' : '\n',
                indentStyle: ts.IndentStyle.Smart,
                insertSpaceAfterCommaDelimiter: true,
                insertSpaceAfterKeywordsInControlFlowStatements: true,
                insertSpaceBeforeAndAfterBinaryOperators: true,
                insertSpaceBeforeFunctionParenthesis: false,
                insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces: true,
            });
            // All spans are UTF-16 coordinates of the original snapshot.
            const parts = [];
            let cursor = 0;
            let position = request.caret;
            let end = request.caret + request.length;
            for (const { span, newText } of edits) {
                const limit = span.start + span.length;
                if (span.start < cursor) throw new Error('Overlapping formatting edits');
                parts.push(source.slice(cursor, span.start), newText);
                cursor = limit;
                const delta = (at) => at < span.start ? 0 :
                    newText.length - Math.min(span.length, at - span.start);
                position += delta(request.caret);
                // An insertion at a nonempty selection's end belongs to
                // the following token. A collapsed caret moves as one unit.
                if (!request.length || request.caret + request.length > span.start) {
                    end += delta(request.caret + request.length);
                }
            }
            parts.push(source.slice(cursor));
            return JSON.stringify({ formatted: parts.join(''), position, length: end - position });
        }
        let completions = [];
        const caret = request.caret;
        if (caret >= 0 && caret <= source.length) {
            const result = service.getCompletionsAtPosition(file, caret, {
                includeCompletionsWithInsertText: true,
                includeCompletionsForModuleExports: false,
            });
            if (result) {
                const word = source.slice(0, caret).match(/[\p{ID_Continue}$]+$/u)?.[0]?.toLowerCase() ?? '';
                completions = result.entries.filter((item) => !item.hasAction &&
                    (!word || item.name.toLowerCase().includes(word)))
                    .slice(0, 80).map((item) => {
                        const identifier = result.optionalReplacementSpan ??
                            { start: caret - word.length, length: word.length };
                        const span = item.replacementSpan ?? identifier;
                        const end = Math.max(span.start + span.length,
                            span.start <= identifier.start ? identifier.start + identifier.length : caret);
                        return {
                            name: item.name,
                            kind: item.kind,
                            text: item.insertText || item.name,
                            start: span.start,
                            length: end - span.start,
                        };
                    });
            }
        }
        return JSON.stringify({ diagnostics, completions });
    };
})()
