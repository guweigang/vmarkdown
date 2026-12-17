(() => {
    const filename = 'plugin.ts';
    const result = ts.transpileModule(__vmd_ts_source, {
        fileName: filename,
        reportDiagnostics: true,
        compilerOptions: {
            target: ts.ScriptTarget.ESNext,
            module: ts.ModuleKind.None,
            sourceMap: true,
        },
    });
    const diagnostic = result.diagnostics.find(item => item.category === ts.DiagnosticCategory.Error);
    if (diagnostic) {
        const position = diagnostic.file?.getLineAndCharacterOfPosition(diagnostic.start ?? 0);
        const detail = ts.flattenDiagnosticMessageText(diagnostic.messageText, '\n');
        throw new Error(position ? `${filename}:${position.line + 1}:${position.character + 1}: ${detail}` : detail);
    }

    // Source Map v3 segments carry the original line as a signed VLQ delta.
    // Keep a line map for editor navigation. Unmapped lines stay zero.
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let originalLine = 0;
    const map = JSON.parse(result.sourceMapText);
    const lines = map.mappings.split(';').map(line => {
        let firstSourceLine = 0;
        for (const segment of line.split(',')) {
            const fields = [];
            let value = 0;
            let shift = 0;
            for (const char of segment) {
                const digit = alphabet.indexOf(char);
                value += (digit & 31) * (2 ** shift);
                shift += 5;
                if (!(digit & 32)) {
                    fields.push((value & 1 ? -1 : 1) * (value >>> 1));
                    value = 0;
                    shift = 0;
                }
            }
            if (fields.length >= 4) {
                originalLine += fields[2];
                if (!firstSourceLine) firstSourceLine = originalLine + 1;
            }
        }
        return firstSourceLine;
    });
    return JSON.stringify({ code: result.outputText, lines });
})()
