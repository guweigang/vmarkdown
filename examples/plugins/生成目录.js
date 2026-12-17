// vmarkdown-plugin: {"apiVersion":3,"id":"org.vmarkdown.outline","name":"目录工具","commands":[{"id":"generate","name":"生成目录","reads":["document.text","markdown.ast"],"writes":["document.edit"],"queries":{"headings":{"kinds":["heading"]}}}]}
function run(command, { source, ast, snapshot }) {
  const headings = ast.queries.headings.filter(node => node.attributes?.anchor);
  const startMarker = '[//]: # (vmarkdown-toc-start)';
  const endMarker = '[//]: # (vmarkdown-toc-end)';
  const eol = source.includes('\r\n') ? '\r\n' : '\n';
  const frontMatter = source.match(/^---\r?\n(?=[\w-]+:)[\s\S]*?\r?\n(?:---|\.\.\.)\r?\n/);
  const prefix = frontMatter?.[0] || '';
  const rest = source.slice(prefix.length);
  const endMarkerLine = eol + endMarker + eol + eol;
  const end = rest.startsWith(startMarker + eol) ? rest.indexOf(endMarkerLine) : -1;
  const previous = end >= 0 ? rest.slice(0, end + endMarkerLine.length) : '';
  const byteLength = text => unescape(encodeURIComponent(text)).length;
  const start = byteLength(prefix);
  const stop = start + byteLength(previous);
  const entries = headings.filter(heading => heading.start >= stop);
  if (!entries.length) return { snapshot, edits: [{ start, end: stop, text: '' }] };
  const levels = [];
  const escapeLabel = label => label.replace(/[\\[\]*_`<>]/g, '\\$&');
  const rows = entries.map(({ attributes: { level, label, anchor } }) => {
    while (levels.length && levels.at(-1) >= level) levels.pop();
    const indent = '  '.repeat(levels.length);
    levels.push(level);
    return indent + '- [' + escapeLabel(label) + '](#' + encodeURIComponent(anchor) + ')';
  });
  return {
    snapshot,
    edits: [{ start, end: stop, text: [startMarker, '', ...rows, '', endMarker, '', ''].join(eol) }],
  };
}
