(() => {
    // TypeScript uses a collator to order suggestions. Bare QuickJS does not
    // supply one, so use a deterministic sort in this compiler-only context.
    globalThis.Intl ??= {};
    Intl.Collator ??= class {
        compare(a, b) { return a < b ? -1 : a > b ? 1 : 0; }
    };

    const files = JSON.parse(__vmd_type_libraries);
    const file = '/plugin.ts';
    const options = {
        strict: true,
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
        if (source !== request.script || version === 0) {
            source = request.script;
            version++;
            diagnostics = [...service.getSyntacticDiagnostics(file), ...service.getSemanticDiagnostics(file)]
                .filter((item) => item.category === ts.DiagnosticCategory.Error && item.start !== undefined)
                .sort((a, b) => a.start - b.start)
                .slice(0, 30)
                .map((item) => ({
                    start: item.start,
                    length: item.length ?? 0,
                    line: item.file.getLineAndCharacterOfPosition(item.start).line + 1,
                    code: item.code,
                    message: ts.flattenDiagnosticMessageText(item.messageText, '\n').slice(0, 400),
                }));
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
