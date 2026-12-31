# MarkDocX 文档自动化 SDK 设计

## 写一个宏

目标是让熟悉 Word VBA 的作者用 TypeScript 或 JavaScript 遍历文档对象，把“针对哪些内容、做什么”写清楚。编辑器负责模板、补全、诊断、预览和撤销。脚本不需要计算 UTF-8 偏移、构造补丁或维护快照令牌。

```ts
// markdocx-plugin: {"apiVersion":3,"id":"local.heading","name":"整理标题","commands":[{"id":"demote","name":"标题降一级","macro":true,"reads":["document.text"],"writes":["document.edit"]}]}
function main({ document }: MarkDocX.Macro) {
  for (const h of document.headings) {
    if (h.level < 6) h.level += 1;
  }
  return "标题已检查";
}
```

进入 **插件 → 插件开发…**，按 **⇧⌘N** 新建宏，Studio 自动生成唯一插件 ID。先运行「标题降一级」查看示例文档差异。想尝试「选区转大写」时，在主窗口选中文字，再点 Studio 的「当前文档」和「试运行」。[随包模板](../examples/plugins/文档宏.ts) 还包含「审校文档」，可为重复标题、空说明图片添加批注，并把“登陆”建议改成“登录”。作者也可从 API 面板复制操作片段。一个文件可以声明多个命令，宏通过 `ctx.command` 区分入口。返回字符串作为结果消息，省略返回值也可以。旧命令保留 `run(commandId, context)`、命名 AST 查询和原有结果校验。每条命令用 `macro: true` 选择新入口。

## 对象与操作

| VBA 中的习惯 | 宏中的写法 | 行为 |
| --- | --- | --- |
| InputBox | ctx.inputs | [业务宏](MACRO_PARAMETERS.md)的本次表单答案。按变量名读取只读字符串，未声明输入时为空对象。仅通过完整性检查的可视化录制宏会请求输入 |
| ActiveDocument | document | 绑定的 Markdown 快照。提供 text、range、paragraphs、headings、tables、links、images、codeBlocks |
| Selection | selection | 选区或 null。给 selection.text 赋值即可替换选区 |
| Range | range | text 为原始 Markdown 片段。支持 replace、insertBefore、insertAfter、delete、find、comment、suggest |
| Find | document.find("旧称") | 字面、区分大小写、非重叠匹配。默认只在正文文本节点中找，跳过代码、链接目标与语法标记 |
| Paragraph | document.paragraphs[0] | 读取段落内容，用段落的 find 限定查找范围 |
| Heading | document.headings[0] | level、label、canSetLevel 和 setLevel(1…6)。也可以直接给 level 赋值。只改 ATX 标题开头的井号，保留行内样式。不能可靠定位时拒绝 |
| Table | document.tables[0].cell(2, 1) | 行列从 1 开始，表头算第一行。单元格替换保留分隔符和外围空白，拒绝会破坏行列结构的值 |
| Comments.Add | range.comment("请核实") | 创建待处理批注 |
| 修订建议 | range.suggest("新文字") | 创建待接受的替换建议，作者可逐条接受或拒绝 |

集合采用普通只读数组，可用 for…of、filter、map 和 length。结构范围由宿主解析器提供。层级语法标记可能位于节点范围之外，无法定位的节点不猜测写入位置。范围的 find 按原始片段匹配，document.find 则使用正文节点。写入值是 Markdown 源码。读取始终来自本次命令开始时的快照，前面的写入不会改变后续遍历。重复或相交的正文修改整批拒绝。

### 整批替换

`document.replaceAll("旧称", "新称")` 返回匹配数量，查找规则与 `document.find` 一致。想只在选区替换，可用 `selection?.replaceAll("旧称", "新称")`。范围查找直接搜索 Markdown 片段，可能匹配代码或网址。给范围的 text 赋值与调用 replace 效果相同。写入后再次读取 text 仍得到原文。

### 源码定位边界

- 标题层级只支持以井号开头的 ATX 标题。遇到下划线式标题，setLevel 会报错，宏可先在控制台检查输入。标题的 label 是可读标题，text 是对应的源码内容。
- 表格按 Markdown 分隔符定位，空单元格可填入文字。不能可靠映射到物理列的表格会跳过。单元格写入不接受竖线或换行符。
- 链接和图片的 url 只读。简单链接的 text 对应链接文字，空说明图片可用 `image.text = "示意图"` 补充说明。复杂嵌套的行内样式可能有一部分语法标记位于解析器给出的范围外，请核对预览后再应用。
- 批注和建议需要非空的原文范围，每批最多 256 条，引文和新内容总计不超过 2 MiB。

## 三个日常任务

以下片段放进 main 中，按需解构 document、selection、command。

```ts
if (!selection) return "请先选中文字";
selection.text = selection.text.toUpperCase();
```

```ts
for (const cell of document.tables.map(t => t.cell(1, 1))) {
  if (cell.text === "Owner") cell.text = "负责人";
}
```

```ts
for (const hit of document.find("登陆")) hit.suggest("登录");
for (const image of document.images) {
  if (!image.alt) image.comment("请补充图片说明");
}
```

## 运行、权限与提交

- 按命令声明 reads。document.text 允许读取全文和由其解析的对象，document.selection 允许读取选区。只读选区的宏不接收正文。未授权的 document 访问会报错。
- writes 中的 document.edit 允许直接修改，review.write 允许添加批注和建议。一次运行只能产生其中一类结果。脚本同步执行，仍由隔离进程承担时间与内存限制。
- SDK 在进程内累计意图并转换成半开 UTF-8 字节范围。宿主独立检查权限、快照、UTF-8 边界和输出大小。抛错、越界、重叠编辑以及过期快照都不能部分提交。
- Studio 默认试运行。示例文档只能预览，真实文档必须明确应用。已安装命令沿用菜单触发方式。目标文档身份、路径和内容必须与运行时一致。直接编辑作为一次撤销，禁止绕过修订跟踪。
- 审阅结果只写入现有 ReviewStore，先检查已保存的磁盘原文，再一次保存整批记录。每条记录保留作者、引文和定位上下文。首版要求关闭修订跟踪以免混用工作稿与原稿偏移。批注和建议通过审阅面板管理，接受前原稿不变。
- 不授予宏额外的文件、网络或自动触发能力。通过[宏属性与录制器](MACRO_AUTHORING.md)配置权限、绑定快捷键和生成可编辑的宏。

## 验收

1. 在中文、emoji、CRLF、重复文字、行内代码、围栏、链接和表格混合的文档上运行，核对真实解析器生成的范围和修改结果。
2. 验证选区独立授权、无权限写入、无效范围、过期快照、错误中断及新旧接口共存。
3. 用原生 Studio 新建、试运行、预览和应用宏，确认单次撤销恢复正文。审阅批次验证持久化、重新加载和接受建议。

- [宏属性与录制器](MACRO_AUTHORING.md)

## VMarkdown Host API · P0

V 端入口为 MarkdownHost。parse 进行等字节引用块投影，parse_projected 对已经投影的编辑器预览执行同一套受限解析，structure 仅用于需要读取原始 HTML 元数据的文档操作。plugin_snapshot 按权限组合 model 与 query，同次调用共用 AST。VJSX 保持原来的 document 集合、命名 AST 查询及 UTF-8 补丁协议。此阶段范围是当前快照，不开放任意文件读写或任意源码的同步 JS 解析器。

## P1 · 原生分享与宿主边界

从当前文稿分享时，MarkdownHost 读取与编辑器一致的预览节点。分享窗口只拿到用于显示的文本块、表格和图片。这个协议不增加 VJSX 权限，也不能用分享块下标替代脚本的 UTF-8 源码范围。宏和插件仍通过宿主的 model 与 query 读取对象并提交修改意图。
