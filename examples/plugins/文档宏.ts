// vmarkdown-plugin: {"apiVersion":3,"id":"org.vmarkdown.macro","name":"文档宏","commands":[{"id":"demote","name":"标题降一级","macro":true,"reads":["document.text"],"writes":["document.edit"]},{"id":"upper","name":"选区转大写","macro":true,"reads":["document.selection"],"writes":["document.edit"]},{"id":"check","name":"审校文档","macro":true,"reads":["document.text"],"writes":["review.write"]}]}

function main(ctx: VMarkdown.Macro) {
  if (ctx.command === "upper") {
    const selection = ctx.selection;
    if (!selection?.text) return "请先在文档中选择文字";
    selection.text = selection.text.toUpperCase();
    return "选区已转为大写";
  }

  const doc = ctx.document;
  if (ctx.command === "demote") {
    const headings = doc.headings.filter(h => h.canSetLevel && h.level < 6);
    for (const heading of headings) heading.level += 1;
    return "调整标题数：" + headings.length;
  }

  const seen = new Set<string>();
  for (const h of doc.headings) {
    if (seen.has(h.label)) h.comment("标题重复，请确认是否需要区分。");
    seen.add(h.label);
  }
  for (const image of doc.images) {
    if (!image.alt) image.comment("请补充图片说明。");
  }
  for (const hit of doc.find("登陆")) hit.suggest("登录");
  console.info("检查段落数", doc.paragraphs.length);
  return "审校完成";
}
