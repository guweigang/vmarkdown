# macOS Plugin Studio 代码编辑器

0.6.0 的 macOS 打包脚本默认在 Plugin Studio 启用 Scintilla。设置 MDX_STUDIO_ENGINE=textkit 可以退回原编辑器。主窗口、Markdown 源码、正文内代码块和 Windows 构建均不切换。预览版沿用基础应用的资源与辅助程序，使用单独的 Bundle ID。本地文稿和脚本仍是真实文件，体验请使用副本。

## 构建

如需独立体验包，在仓库根目录执行以下命令，传入与当前源码版本配套的 Apple Silicon 应用包。

```sh
bash desktop/scintilla/preview.sh dist/brackets-060/MarkDocX.app
```

构建沿用仓库固定的 V 编译器及 vlang/ui 版本。可以用 VEXE 和 UI_DIR 指定位置。脚本检查 Scintilla 5.7.0 及 Lexilla 5.6.0 的 SHA-256，只编译 Cocoa 和用于脚本的 LexCPP，采用本地 ad hoc 签名。预览包位于 dist/studio-sci/MarkDocX-Studio-Scintilla-arm64.zip。

- ui.patch 只应用于本次构建的 UI 模块副本，只拦截 Plugin Studio 代码区的 ID。查找输入框、其他窗口与 Markdown 编辑器仍使用原生 UI 接口。
- 每个脚本标签的视图树各自持有一个 ScintillaView，保留自己的撤销栈、折叠、选区与滚动。切换主题、自动折行、查找和语言服务刷新时不重建控件。
- Scintilla 内部使用 UTF-8 字节偏移，界面和 TypeScript 语言服务使用 UTF-16。统一通过 SCI_POSITIONRELATIVECODEUNITS 和 SCI_COUNTCODEUNITS 转换。诊断、搜索和匹配括号使用不同的绘制通道。
- composition.patch 将中文预编辑时的选区删除纳入临时编辑，取消时还原原文和选区。中文提交、补全替换各自成组撤销。上游升级需要重新验证。
- 类型、补全、参数提示、定义跳转和格式化仍由现有 MarkDocX 语言服务提供。当前保留 128 KiB 的语言服务限制。LexCPP 负责着色，复杂 TS 语法的色彩层次仍有提升空间。

## 回归

从仓库根目录执行 `bash desktop/scintilla/test.sh dist/brackets-060/MarkDocX.app 采购报告.md`。需要实测系统拼音时追加 `--pinyin`，保持测试窗口在前台。

原生测试构建沿用 preview.sh 的模块准备和链接方式。编译 Studio.mm 时设置 MDX_TEST_FLAG=-DMDX_STUDIO_TEST，V 编译增加 -d desktop_ui_test。使用单独的测试应用、测试目录与采购报价单副本，设置 VMD_TEST_PLUGINS 指向测试插件目录。

- VMD_TEST_CASE=studio-scintilla 覆盖中文替换、取消、撤销重做、切标签、折行、折叠、括号与查找。
- 单独增加 VMD_TEST_COMPLETION=1 测试配对输入、缩进、注释、替换、自动补全与撤销。VMD_TEST_STUDIO_SNAPSHOTS 指向已创建的截图目录。
- 单独增加 VMD_TEST_IME=1 使用系统简体拼音。要求测试窗口持有焦点，系统允许发送键盘事件。测试进程通过 CGEventPostToPid 只向自身发送拼音按键。用 nihao 测 Esc、转移焦点、重新选词、撤销重做和切换标签。每次启动执行三轮，完成后恢复原输入源。
- VMD_TEST_CASE=studio-navigation 使用文档宏和阶梯折扣脚本验证嵌套调用、SDK 声明、跳转与返回、试运行 96。
- VMD_TEST_CASE=read-only-save-close 和 VMD_TEST_READ_ONLY_SOURCE=1 验证 Markdown 源码模式，夹具与 desktop/test-macos.sh 一致。

## Markdown 源码模式评估

**决定先保留 AppKit 文本视图。** 后续可优先验证长文件和代码围栏密集的 Markdown。两款脚本原型的计时没有包含现有 Markdown 编辑器，也未计入大纲解析与跨视图同步，无法用来估算源码模式的收益。

| 关注点 | 当前实现与迁移成本 |
| --- | --- |
| 长文件 | editor.v 的 window_source_gutter 已按视口限制行号数量，文本仍完整驻留。source_highlight_darwin.v 仍遍历全文着色。Scintilla 能处理可见行与样式增量更新，但若每次都取全文、重建大纲、重新解析，瓶颈依旧存在。 |
| 语义 | editor.v 的 read_editor 和 sync_source_outline 把源码变更传给文档与大纲。未来即使换控件，仍由 VMarkdown Host 产生文档结构与定位。不可让 Lexilla 的 Markdown 规则另行定义标题、表格、扩展语法或批注锚点。 |
| 阅读与定位 | editor.v 的 capture_view、apply_editor_selection、source_caret_y 和 visual_input_darwin.v 的保存后滚动恢复依赖原生字符位置和行高。软折行、中文、emoji、制表符、CRLF、最后一行换行都需要位置往返验证。 |
| 修改保护 | 只读和修订跟踪会限制源码编辑，跟踪状态会显示原始文本。切换编辑面、冲突重试、自动恢复不能把展示文本写回草稿，也不能多出第二份独立历史。 |
| 平台复用 | Windows 的 native_document_windows.v 已有 Scintilla 实验。可共享字节位置、选区和增量编辑契约。输入法、无障碍、布局与系统菜单仍要按平台验证。 |

建议用同一份采购报告扩展至约 100 KiB、1 MiB 和 5 MiB，比较打开到可输入、连续中文输入到显示的 P95、切换视图耗时与峰值内存。对照普通文本和大量代码围栏两组。先分别计时文本控件、语法着色、文档解析与大纲更新。若耗时主要来自全文解析，优先优化宿主。若控件是主要瓶颈，再以独立构建验证 Scintilla，并要求中文撤销、原稿字节、双向定位、只读与恢复全部通过后再决定是否切换。
