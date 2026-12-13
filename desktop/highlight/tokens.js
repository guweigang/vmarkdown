"use strict";

function vmdHighlight(source, language) {
    if (!hljs.getLanguage(language)) return "[]";

    // Highlight.js returns escaped text and nested span tags. Read its scopes
    // and count UTF-16 positions without putting the markup into a document.
    const html = hljs.highlight(source, { language, ignoreIllegals: true }).value;
    const scopes = [];
    const tokens = [];
    let offset = 0;
    for (const part of html.matchAll(/<span class="([^"]+)">|<\/span>|[^<]+/g)) {
        if (part[1]) {
            scopes.push(part[1].split(" ")[0].replace(/^hljs-/, ""));
        } else if (part[0] === "</span>") {
            scopes.pop();
        } else {
            const end = offset + part[0].replace(/&(?:amp|lt|gt|quot|#x27);/g, "_").length;
            if (scopes.length) tokens.push({ start: offset, end, scope: scopes.at(-1) });
            offset = end;
        }
    }
    return JSON.stringify(offset === source.length ? tokens : []);
}
