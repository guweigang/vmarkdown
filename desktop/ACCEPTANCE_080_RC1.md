# MarkDocX 0.8.0-rc.1 验收记录

2027-01-02 · Apple Silicon · ad hoc · 暂不发布

冻结 A–E。以下结果区分原生测试窗口、生产包辅助程序和真实前台交互。原生测试复用 Alpha 7 末轮编译的测试程序。本轮应用逻辑只调整了 Agent 工具说明，真实模型测试使用重新构建的 RC1 辅助程序。

| 范围 | 已验证 | 证据（本机 dist/rc080） |
| --- | --- | --- |
| A | 变量、同段多处绑定、单元格、图表、只读与撤销重做 | first.log、two.log、three.log |
| B | 模板填报、设计、条件、明细、模板库、取消、生成和重开 | 同上 |
| C | CSV、JSON、XLSX，列映射、冲突、公式与图表 | 同上 |
| D–E | 比较禁止写入，拒绝过期预览、错误标签，授权取消与允许，保存重开、断开 | 三轮均通过。文件选择注入测试路径，授权用原生弹窗与自动响应 |
| 兼容性 | 0.7 阶段保留的测试样本，Markdown 转 MDocX、异地导出、图片、布局、批注回复与修订、共享快照 | legacy.log 中的转换断言通过，随后等待 Plugin Studio 窗口激活超时。未覆盖实际覆盖安装升级 |
| 测试集 | desktop 的 75 个 V 测试文件、21 项 Node 测试、随包插件和 Agent 边界 | all.log、node.log、helpers.log |
| WorkBuddy | DeepSeek 4.1 Flash 真实选工具 10/10。两组模拟采购单元格分别得到 5250、5370，各 5 个引用 | real.log、calc.log。只发送合成问题与测试数据，未从聊天窗口发起 |
| 安装包 | 生产优化构建、签名、校验和、只读挂载、拖放安装布局、资源 | package.log |

## 复现与修正

“用四月的 Excel 更新这份采购报告”原本选择 refresh，可能误用当前绑定。已补充操作参数的来源语义，指定月份文件应选 change。没有加关键词路由。运行 python3 desktop/tests/data_agent_live.py 跟应用路径、--model workbuddy-ai/deepseek-v4.1-flash 和 --port 3425 可复测。该命令会通过本机网关调用外部模型。

## 尚未放行

锁屏期间前台测试无法获取 keyWindow。解锁后继续检查 Plugin Studio 当前文稿、双语编辑、多轮窗口操作、1200 段输入与交付、真实升级保留和从聊天窗口发起的授权流程。未发布，未替换已安装应用。
