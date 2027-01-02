// The host checks the returned batch independently. All ranges belong to
// the same snapshot, even after a macro has queued replacements.
function __vmd_macro(main, command, input) {
    const edits = [], reviews = [];
    const text = input.source ?? input.selection?.text ?? '';
    const origin = input.source === undefined ? input.selection?.start ?? 0 : 0;
    // Map JS indices to Markdown bytes once. The slot inside a surrogate
    // pair is never an addressable boundary.
    const bytes = new Uint32Array(text.length + 1);
    let offset = origin;
    for (let i = 0; i < text.length; i++) {
        bytes[i] = offset;
        const c = text.codePointAt(i);
        offset += c < 128 ? 1 : c < 2048 ? 2 : c < 65536 ? 3 : 4;
        if (c >= 65536) bytes[++i] = offset - 1;
    }
    bytes[text.length] = offset;

    function index(byte) {
        let lo = 0, hi = text.length;
        while (lo < hi) {
            const mid = (lo + hi) >>> 1;
            if (bytes[mid] < byte) lo = mid + 1;
            else hi = mid;
        }
        if (bytes[lo] !== byte || (lo < text.length && (text.charCodeAt(lo) & 0xfc00) === 0xdc00))
            throw new Error('Invalid UTF-8 source boundary');
        return lo;
    }
    function string(value) {
        if (typeof value !== 'string' || /[\uD800-\uDFFF]/u.test(value))
            throw new TypeError('Expected a Unicode string');
        return value;
    }
    function find(start, end, needle, cell = false) {
        if (!string(needle)) throw new Error('Empty search text');
        const hits = [];
        const haystack = text.slice(start, end);
        for (let i = start; i + needle.length <= end;) {
            const next = haystack.indexOf(needle, i - start);
            if (next < 0) break;
            i = start + next;
            hits.push(new Range(i, i + needle.length, cell));
            i += needle.length;
        }
        return hits;
    }
    function replaceAll(needle, replacement) {
        string(replacement);
        const matches = this.find(needle);
        for (const match of matches) match.replace(replacement);
        return matches.length;
    }
    class Range {
        constructor(start, end, cell = false) {
            this.a = start;
            this.b = end;
            this.cellValue = cell;
        }
        get text() { return text.slice(this.a, this.b); }
        set text(value) { this.replace(value); }
        replaceAll(needle, value) { return replaceAll.call(this, needle, value); }
        find(needle) { return find(this.a, this.b, needle, this.cellValue); }
        queue(start, end, value, kind) {
            string(value);
            if (this.cellValue && kind !== 'comment' && /[|\r\n]/.test(value))
                throw new Error('A table cell cannot contain a pipe or a line break');
            const patch = {start: bytes[start], end: bytes[end], text: value};
            if (kind) reviews.push({...patch, kind});
            else edits.push(patch);
        }
        replace(value) { this.queue(this.a, this.b, value); }
        delete() { this.replace(''); }
        insertBefore(value) { this.queue(this.a, this.a, value); }
        insertAfter(value) { this.queue(this.b, this.b, value); }
        comment(value) { this.queue(this.a, this.b, value, 'comment'); }
        suggest(value) { this.queue(this.a, this.b, value, 'replacement'); }
    }
    const range = node => new Range(index(node.start), index(node.end));
    const groups = {paragraphs: [], headings: [], links: [], images: [], tables: [], codeBlocks: []};
    const plain = [];
    for (const node of input.model ?? []) {
        if (node.kind === 'text') { plain.push(node); continue; }
        if (node.kind === 'table') {
            const rows = node.rows.map(row => Object.freeze(row.map(cell =>
                Object.freeze(new Range(index(cell.start), index(cell.end), true)))));
            groups.tables.push(Object.freeze({
                rows: Object.freeze(rows),
                cell(row, column) {
                    const cell = rows[row - 1]?.[column - 1];
                    if (!cell) throw new RangeError('Table cell outside the table (count from 1)');
                    return cell;
                }
            }));
            continue;
        }
        const item = range(node);
        switch (node.kind) {
            case 'heading':
                item.canSetLevel = node.marker >= 0;
                Object.defineProperty(item, 'level', {
                    enumerable: true, get: () => node.level, set: level => item.setLevel(level)
                });
                item.label = node.label ?? '';
                item.setLevel = level => {
                    if (!Number.isInteger(level) || level < 1 || level > 6)
                        throw new RangeError('Heading level must be 1–6');
                    if (node.marker < 0) throw new Error('Expected an ATX heading');
                    const start = index(node.marker);
                    if (level !== node.level) item.queue(start, start + node.level, '#'.repeat(level));
                };
                groups.headings.push(item);
                break;
            case 'paragraph': groups.paragraphs.push(item); break;
            case 'link': item.url = node.url ?? ''; groups.links.push(item); break;
            case 'image':
                item.url = node.url ?? '';
                item.alt = node.label ?? '';
                if (!item.alt && item.text === '![]') {
                    const anchor = item.a;
                    item.a = item.b = anchor + 2;
                    item.comment = value => item.queue(anchor, anchor + 3, value, 'comment');
                    item.suggest = value => item.queue(anchor, anchor + 3, '![' + string(value) + ']', 'replacement');
                }
                groups.images.push(item);
                break;
            case 'code_block': item.language = node.label ?? ''; groups.codeBlocks.push(item); break;
        }
        Object.freeze(item);
    }
    for (const items of Object.values(groups)) Object.freeze(items);
    const document = Object.freeze({
        ...groups, text, replaceAll, range: Object.freeze(new Range(0, text.length)),
        find(needle) {
            if (!string(needle)) throw new Error('Empty search text');
            return plain.flatMap(node => find(index(node.start), index(node.end), needle));
        }
    });
    let requested;
    const context = Object.freeze({
        data: Object.freeze({request(operation) {
            if (!input.dataEnabled || requested !== undefined || typeof operation !== 'string')
                throw Error('Declare document.data and request one operation');
            requested = operation;
        }}),
        command,
        inputs: Object.freeze(Object.assign(Object.create(null), input.inputs ?? {})),
        selection: input.selection ? Object.freeze(range(input.selection)) : null,
        get document() {
            if (input.source === undefined) throw new Error('Declare document.text to access document');
            return document;
        }
    });
    const message = main(context);
    if (requested !== undefined) {
        if (message !== undefined || edits.length || reviews.length) throw Error('Use data requests alone');
        return {snapshot: input.snapshot, dataRequest: requested};
    }
    if (message !== undefined && typeof message !== 'string')
        throw new TypeError('main must return a string or nothing, synchronously');
    if (edits.length && reviews.length) throw new Error('Separate document edits and review actions');
    return {snapshot: input.snapshot, edits, reviews, message: message ?? ''};
}
