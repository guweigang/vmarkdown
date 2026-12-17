// vmarkdown-plugin: {"apiVersion":3,"id":"org.vmarkdown.links","name":"链接工具","commands":[{"id":"count","name":"统计链接","reads":["markdown.ast"],"writes":[],"queries":{"links":{"kinds":["link","wiki_link"]}}},{"id":"organize","name":"整理链接","reads":["document.text","document.selection","markdown.ast"],"writes":["document.edit"],"queries":{"links":{"kinds":["link"]},"selected-links":{"kinds":["link"],"scope":"selection"}}}]}

type LinkQuery = 'links' | 'selected-links';

function run(command: 'count' | 'organize', context: VMarkdown.AstContext<LinkQuery>): VMarkdown.Result {
  const { source, selection, ast, snapshot } = context;
  if (command === 'count') {
    return { message: '链接数：' + ast.queries.links.length };
  }

  if (source === undefined) throw new Error('The command requires document.text.');
  const links = selection && selection.start !== selection.end
    ? ast.queries["selected-links"]
    : ast.queries.links;
  const sourceBytes = unescape(encodeURIComponent(source));
  const edits: VMarkdown.Edit[] = [];

  for (const { start, end, attributes } of links) {
    // Preserve destinations, Markdown formatting and reference link labels.
    if (!attributes || typeof attributes.text !== 'string' || start < 1
        || sourceBytes[start - 1] !== '[' || sourceBytes.slice(end, end + 2) !== '](') continue;
    const original = decodeURIComponent(escape(sourceBytes.slice(start, end)));
    if (original !== attributes.text || /[\r\n]/.test(original)) continue;
    const text = original.replace(/^[ \t]+|[ \t]+$/g, '').replace(/[ \t]+/g, ' ');
    if (text && text !== original) edits.push({ start, end, text });
  }

  return { snapshot, edits, message: '已整理链接：' + edits.length };
}
