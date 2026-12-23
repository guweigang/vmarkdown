// Console output stays separate from the plugin result and stdout protocol.
(() => {
    let output = '';
    let count = 0;
    const write = level => (...values) => {
        if (count >= 40 || output.length >= 8192) return;
        count++;
        const line = values.slice(0, 16).map(value => {
            try {
                return typeof value === 'string' ? value : JSON.stringify(value) ?? String(value);
            } catch { return '[unprintable]'; }
        }).join(' ').slice(0, 500);
        output = (output + level + ' ' + line + '\n').slice(0, 8192);
    };
    Object.defineProperty(globalThis, '__vmd_log', { get: () => output });
    globalThis.console = Object.freeze({
        log: write('·'), info: write('i'), warn: write('⚠'), error: write('!')
    });
})();
