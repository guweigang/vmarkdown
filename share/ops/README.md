# Altare 共享实例守护

部署位置为 /opt/vhttpd-website-ops。保留主机原有 watch.py 和 run。启动入口 start 由 Altare 控制台登录脚本和服务启动脚本调用。guardian.py 使用独立排他锁，检测已有 watch.lock 时只观察。锁释放后启动 watch.py，由它检查进程参数、端口并接管或启动 website 实例。守护程序短时间连续退出时按 1 到 30 秒退避。正常运行超过 30 秒后退出可立即恢复。

- 在运维目录查看 guardian.log、watch.log 和实例 process.log。用 /proc 核对命令行，PID 文件可能过期。
- 维护前在运维目录创建 maintenance 文件，两个守护层都会暂停补启。该标记不会停止已运行的服务。结束维护后移除标记并检查日志、旧链接、账号列表和批注拉取。
- 监护程序本身由启动入口拉起。若其单独退出，现有 watch.py 继续工作，重新执行 ./start 即可重新纳管。重复执行安全。
- 回退时先恢复 start.before-guardian 到 start，核对 guardian.pid 与进程命令行后只向该监护进程发送 TERM。保留 watch.py 和 VHTTPD。若 watch.lock 无持有者，再执行恢复后的启动脚本。
- 隔离回归使用 ./start probe。事先在 probe 目录准备仅监听回环地址的配置、应用和 readonly 标记，使用 47569 与 49579 端口。仅对经命令行核实带 probe 参数的进程及使用 probe/vhttpd.toml 的实例做故障注入。禁止对共享实例做此测试。

本机制处理进程退出，不检测进程卡死。没有整机重启、数据库迁移或更改其他站点配置的要求。
