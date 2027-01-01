# MarkDocX 独立编辑器实验

在仓库根目录用 bash experiments/editor-lab/build.sh 构建。需 Apple Silicon、macOS 15+、Xcode、SwiftPM 和 Python 3。脚本使用 dist/editor-lab 作为工作目录，只读引用 dist/brackets-060/MarkDocX.app 中已有的 markdocx-script、类型和图标。首次构建会下载源码，在本地副本上执行 adapt.py。未接入正式版构建。

运行 bash experiments/editor-lab/qa.sh 做三轮对照。脚本会启动实验窗口，在 dist/editor-lab/qa 下保存窗口截图及最近一轮日志。截图需要录屏权限。两边共用相同 AppKit 窗口、类型服务和示例。脚本不会向前台发送按键。真实拼音、焦点和菜单操作需另行验证。
