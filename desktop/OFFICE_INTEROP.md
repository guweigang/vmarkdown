# Office 互操作第一阶段 · 导出 Word 交付副本

## 用户流程
从「文件 → 导出 Word 文档…」调用。以当前标签已上屏的 Markdown 快照为准，允许只读和未保存稿。输入法候选期间不启动导出。显示兼容性和缺图提示，允许取消。由用户选择独立的 .docx 路径，禁止覆盖打开的原稿。生成完成后原子替换目标，失败或取消保留旧文件。原稿、保存状态、撤销栈与修订记录不变。

## 技术选择
[Microsoft MarkItDown](https://github.com/microsoft/markitdown) 面向 Word 等格式到 Markdown 的内容提取，后续可评估用于导入预览。写出方向使用桌面端现有 V Markdown AST 与 szip 生成 OOXML。无需随应用分发 Python、.NET 或 Office。[Open XML SDK](https://github.com/dotnet/Open-XML-SDK) 可用于外部校验。

## 映射与边界
- 标题使用 Word 大纲样式，正文保留粗体、斜体、删除线、下划线、行内代码和换行。列表使用编号定义。外部网页和邮件链接通过独立关系引用。
- 表格使用 Word 原生行列与重复表头。导出当前单元格显示文字，不运行宏或重新计算用户函数。脚本、审阅历史与编辑元数据不写入交付副本。
- 本地 PNG、JPEG 嵌入包中，保留替代文字与尺寸，按版心等比缩小。默认限制在文档目录内，不联网。缺失或越界图片用可见占位符。图题保留正文，图号和引用暂为静态。显式分页符映射为分页。环绕与分节参数、复杂表格样式、页眉页脚等后续单独验证。
- 固定包内路径、关系编号和 XML 转义。对不支持的内容提前说明，避免静默丢失。Word 自行分页，固定版式交付继续用 PDF。

## 验收
用采购报告和环绕版分别检查中文路径、重复图片、图题、超链接、分页、空单元格与列表。检查 ZIP、XML 和关系目标，在 Microsoft Word 打开并核对表格、图片和段落。覆盖取消、缺图、原稿保护，验证导出前后字节一致。下一阶段再处理 DOCX 导入预览与 XLSX 数据映射。

## 引擎选择与验证记录

当前桌面端由 V 负责 AST、资源边界、XML、关系与 ZIP。微软 Open XML SDK 是 .NET 工具，在开发环境用 DocumentFormat.OpenXml 3.3.0 的 OpenXmlValidator 独立验证生成文件。运行 MarkDocX 无需安装 SDK。两份采购报告样本校验均无错误，macOS Word 识别了两份报告各自的两张图和外部链接。图片版在 Word 中修改标题、保存再打开后仍有一张表、两张图和完整链接。

用 0.6.0 的 markdocx-script 在 plugin 模式试验 [docx.js](https://docx.js.org/api/classes/index.Packer.html) 9.5.1 的 IIFE 包。可加载 Document 并创建含中文段落的对象。Packer.toArrayBuffer 返回 Promise，当前同步 JSON 插件协议拒绝该返回值。插件的运行时也没有 Node Buffer 和浏览器 Blob。此结论针对现有宿主接口，不代表 QuickJS 无法执行异步任务。

保留 V 写包路径。若要允许 Plugin Studio 定制导出，先设计可验证的样式、字段和模板映射，VJSX 只返回结构化规则，资源访问、目标路径和文件写入由宿主管理。只有在复杂修订或域的维护成本显著增加时，再对比专用 .NET 进程或独立的异步 JS 转换器。上述插件接口尚未实现。

在 macOS 使用桌面回归脚本相同的 UI 模块准备步骤。设置 MARKDOCX_TEST_WORD_DIR 为一个空的输出目录，运行 desktop/docx_darwin_test.v 即可保留用于 Word 和 SDK 验收的中文文件名样本。样本图片采用项目图标作为测试占位图。

模块边界和扩展契约见 [voffice 设计](VOFFICE.md)。

高保真排版及动态域的后续实现见 [DOCX 高保真交付](DOCX_FIDELITY.md)。

导入见 [DOCX 高保真导入](DOCX_IMPORT_FIDELITY.md)。

协作交付见 [Word 双向审阅](DOCX_REVIEW.md)。交付副本保留原有语义，审阅副本须在导出时显式选择。

收到修订后的副本时，在原 Markdown 标签使用[比较并合并 Word 回传稿](DOCX_MERGE.md)。对应的本机基准和导出版本号均须可用。

对可定位的顶层表格，可[逐项合并单元格、行列与矩形合并区域](DOCX_TABLE_MERGE.md)。导出仍使用公式结果，回传后使用本地公式计算。
