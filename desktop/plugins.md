# VMarkdown Desktop 本地插件契约

macOS Desktop 的插件接口使用 `apiVersion: 3`。插件在 TypeScript 或 JavaScript 文件首行声明自己的稳定 ID 和命令列表。宿主校验每条命令的能力，按声明读取当前文档，并调用 `run(commandId, context)`。

## 安装与命令标识

通过 **插件 → 安装本地插件…** 选择 UTF-8 编码的 `.ts` 或 `.js` 脚本。VMarkdown 用插件 ID 和原扩展名作为安装文件名，将副本保存到 `~/Library/Application Support/VMarkdown/Plugins`。同一个插件 ID 只能安装一次。脚本重新命名不影响 ID，插件和命令的显示名可以独立修改。重启 VMarkdown 可刷新手动更新的命令清单。

插件 ID 全局唯一，命令 ID 在该插件内唯一。两者均使用小写 ASCII 字母、数字、点、连字符或下划线，以字母或数字开头。宿主用 `插件 ID + 命令 ID` 路由，文件顺序和命令顺序均不参与匹配。清单在加载和调用时读取。插件命令在独立的 vjsx 进程执行。

最小的只读命令示例：

```js
// vmarkdown-plugin: {"apiVersion":3,"id":"com.example.links","name":"链接工具","commands":[{"id":"count","name":"统计链接","reads":["markdown.ast"],"writes":[],"queries":{"links":{"kinds":["link","wiki_link"]}}}]}
function run(commandId, { ast }) {
  return { message: '链接数：' + ast.queries.links.length };
}
```

## 在 VMarkdown 中开发

打开 **插件 → 插件开发…**。内置编辑器支持 TypeScript 和 JavaScript 高亮。**从模板新建** 会打开带类型定义的「链接工具」源码，并为这份草稿生成新的稳定插件 ID。也可以打开已有脚本，或将草稿另存后从 **插件 → 安装本地插件…** 安装。

在右侧选择命令和输入文档，再点 **试运行**。**示例文档** 可用于独立调试。选 **当前文档** 时使用打开开发页前捕获的编辑缓冲区和选区。试运行只展示消息和改动预览；点 **应用到文档** 才提交，单次 **⌘Z** 撤销整批改动。示例文档的结果仅供预览。

TS 文件由随包的 vjsx helper 转译。脚本在隔离上下文执行，宿主能力和 `run(commandId, context)` 契约与 JS 相同。

内置 TypeScript Language Service 会在输入后检查单文件脚本。输入成员名会弹出补全，用 **↑ / ↓** 选择，**Tab / Enter** 插入，**Esc** 关闭。右侧的 TypeScript 诊断可点击，跳到出错范围；试运行错误会显示在底部，点 **详情…** 可查看原始错误和调用栈，点 **跳到错误** 可定位已知的源码行。服务只在编辑 TypeScript 插件时按需启动，关闭开发页或空闲后释放进程。开发、转译和执行都无需 Node.js。

内置 [宿主类型声明](plugin-sdk/vmarkdown.d.ts) 提供 `VMarkdown.Context`、`VMarkdown.AstContext`、`VMarkdown.AstNode`、`VMarkdown.Edit` 和 `VMarkdown.Result`。如果命令始终声明 `markdown.ast`，可以用 `VMarkdown.AstContext<'links'>` 为 `context.ast.queries` 中的查询名提供补全。使用外部编辑器时，可以将声明文件纳入自己的 TypeScript 项目。

已安装插件运行失败时，发起命令的文档标签底部会显示摘要。点 **详情…** 可查看插件的完整路径、可定位的源码行和原始错误。点击详情中的文件路径和行号，会打开插件编辑器并选中该行。

## 输入与 AST 查询

命令从当前标签捕获一份快照。只读命令保留当前模式。写入命令在修订关闭时可用，实际应用修改时进入 **编辑** 模式，改动可用 **⌘Z** 撤销。缓冲区含尚未保存的编辑，选区与 AST 均源于这份快照。每次调用都会收到 `context.snapshot`，用于标识这次调用的文档快照。

| 能力 | 宿主提供的字段或操作 |
| --- | --- |
| `document.text`（读） | `context.source`，Markdown 缓冲区 |
| `document.selection`（读） | `context.selection`，源码选区 `{ start, end, text }`。没有可映射的范围时为 `null` |
| `markdown.ast`（读） | `context.ast`，包含查询接口版本 `version: 1` 和命名查询结果 `queries` |
| `document.edit`（写） | 允许返回一组替换，由宿主校验并统一提交 |

命令在清单的 `queries` 里命名查询。宿主解析一次 AST，只将匹配结果注入脚本。下例把 `selected-links` 限制在当前选区，把 `first-links` 限制在前 120 个 UTF-8 字节内：

```json
{
  "selected-links": { "kinds": ["link"], "scope": "selection" },
  "first-links": { "kinds": ["link"], "range": { "start": 0, "end": 120 } }
}
```

- `kinds` 接受 vmarkdown 的 AST 节点类型，例如 `heading`、`link`、`wiki_link`、`code_block`。空列表表示匹配全部类型。
- 省略 `scope` 和 `range` 时查询全文。`scope: "selection"` 使用运行命令时的非空选区，没有选区时该查询返回空数组。`range` 使用快照中的半开 UTF-8 字节区间，需要落在字符边界。范围查询仅返回源码区间完整落在范围内的节点。
- 结果按 AST 前序排列，每项含 `kind`、`path`、`depth`、`start`、`end`，有附加信息时提供 `attributes`。标题提供层级及可用的标签和锚点。链接提供 URL，纯文本链接提供标签文字。链接节点的源码区间对应标签；未知或不可定位的偏移以 `-1` 表示。

插件在独立的 QuickJS 会话中运行。宿主按命令声明提供数据快照，文件系统、网络、进程、模块加载和编辑器对象均未开放。

## 一次提交与撤销

`run(commandId, context)` 返回可序列化的 JSON 对象。只读命令可以返回 `{ message: "处理完成" }`，状态栏会显示消息。编辑命令返回：

```js
return {
  snapshot: context.snapshot,
  edits: [
    { start: 4, end: 8, text: "一" },
    { start: 16, end: 20, text: "二" },
  ],
  message: "已应用两处修改",
};
```

所有区间使用**同一份原始快照**里的半开字节坐标。前一项的长度变化无需补偿到后续项。执行后，宿主检查返回的快照标识、活动标签 ID、路径和缓冲区内容，并确认仍处于可编辑状态。错用快照、越界、拆分 UTF-8 字符、区间重叠或共享起点都会使整批编辑失败。校验完成后生成一次预览并一起提交，实际发生文字修改时只生成一条撤销记录。按一次 **⌘Z** 即可一起撤销。文档通过常规保存命令写回文件。

当前上限为输入文档 2 MiB、每批替换文本合计 2 MiB。单次脚本执行时限为 2 秒，QuickJS 内存上限为 96 MiB。

## 随包示例

- [链接工具.ts](../examples/plugins/链接工具.ts) 和 [对应的 JS 示例](../examples/plugins/链接工具.js) 共用同一个插件 ID，同时提供 **统计链接** 和 **整理链接**。统计按节点类型查询链接；整理会处理选区内或全文的普通行内链接，合并标签中的多余空白，保留 URL、标题和行内格式。
- [生成目录.js](../examples/plugins/生成目录.js) 用标题查询生成或更新目录。

所有插件均按 v3 清单发现和运行。已有脚本需更新声明、入口参数和返回值后重新安装。
