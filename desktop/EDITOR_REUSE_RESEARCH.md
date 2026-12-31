# MarkDocX 的 macOS 编辑器选型调研

范围为所见即所得正文、Markdown 源码和 Plugin Studio。以下为选型建议，尚未切换生产依赖。

## 已确认的复用边界

- 正文在 [visual_mapping.v](visual_mapping.v) 维护源码字节和预览位置的关系。[paged_edit.v](paged_edit.v) 把分页、修订和撤销关联到文稿。按 [架构约定](../ARCHITECTURE.md)，文档语义由 VMarkdown Host 负责。新控件的语法树只能辅助显示。
- Studio 已使用 vlang/ui、AppKit 和 TypeScript。[语言服务](../cmd/desktop-script/language_service.js) 提供定义、参数、悬停、格式化与补全。[显示层](studio_display_darwin.h) 负责本地绘制、折叠和浮窗。替换其中一层不要求改写 VJSX 或插件 API。
- 以本地 VJSX 的 TypeScript 5.9.3 在 Node 中读取[链接工具](../examples/plugins/链接工具.ts)，调用 getBraceMatchingAtPosition，函数参数两端都返回 UTF-16 位置 482 与 553，函数体返回 572 与 1703，数组访问返回 887 与 904，字符串内的右方括号无匹配。getOutliningSpans 返回 9 个范围。仅验证语言服务能力，未测跨进程耗时和绘制。建议编辑后异步缓存结构，按脚本文档与版本丢弃过期结果。光标移动不应阻塞等待进程。

## 候选和取舍

| 项目 | 值得借用的部分 | 引入前需要验证 |
| --- | --- | --- |
| [MarkdownKit](https://github.com/emdzej/markdownkit) · Apache-2.0 | TextKit 2 原位编辑、表格编辑、列宽调整 | 公式和列宽采用其自己的 Markdown 表达。需证明能禁用独立语义处理并无损保留 MarkDocX 元数据 |
| [swift-markdown-engine](https://github.com/werk-42/swift-markdown-engine) · Apache-2.0 | 原生富文本、图片、公式及源码标记显隐 | 能否接收宿主提供的范围，如何保留跨页选区与审阅定位 |
| [CodeEditSourceEditor](https://github.com/CodeEditApp/CodeEditSourceEditor) · MIT | AppKit 接口、Tree-sitter、括号、补全和诊断展示 | 作者提示仍在开发中。需验证输入法、折叠、Swift 桥接和依赖升级成本 |
| [Scintilla](https://www.scintilla.org/ScintillaDoc.html) · [许可](https://www.scintilla.org/License.txt) | Cocoa 代码控件、括号指示器、折叠、调用提示 | 文本字节与 UTF-16 的转换、系统输入与辅助功能、C++ 构建 |
| [CodeMirror 6](https://github.com/codemirror/language) · MIT | 源码模式、折叠、括号和扩展接口。[MarkEdit](https://github.com/MarkEdit-app/MarkEdit) 是 macOS 实例 | 仅作为可接受 WebKit 时的备选，验证快捷键、焦点、中文输入和资源开销 |
| [STTextView](https://github.com/krzyzanowskim/STTextView/blob/main/LICENSE.md) | TextKit 2 文本控件 | GPLv3 或商业授权，当前 MIT 分发方案下先搁置 |

## 推荐验证顺序

1. 保留当前正文与发布分支。先扩展 TypeScript 服务，采用现有 Studio 绘制，覆盖正则、模板字符串插值、中文、表情与不完整代码。保留本地快速回退。
2. 若仍有编辑控件问题，先在独立实验窗口接 CodeEditSourceEditor。复用现有语言服务，避免两个组件重复处理括号、补全、撤销和快捷键。用相同脚本与当前实现对照，必要时再试 Scintilla。
3. 对照覆盖左右端点、跨行折叠、拼音候选取消、连续撤销、切换标签恢复、⌘点击定义、只读限制、深浅色和高分屏。记录输入到绘制的 P95、首次打开耗时与内存。发生丢字、错误编辑或选区串文档即停止替换。
4. 正文另用采购报告检验 Markdown 与 MDocX 往返、表格公式、图片题注、跨页修订与 PDF。未验证宿主映射与数据保真前，只借鉴交互。
