# AU05 语音圆盘

保留 VibeVoice 1.1、GrokVoice 及 Studio 原预设。安装器专用于此机的 AU05，依赖原有 ChatGPT-dots、旋钮触发器模板、VibeVoice 启动器和 Xcode 命令行工具。首次部署用 python3 install.py，重复运行会拒绝覆盖。安装位置为 ~/Library/Application Support/VibeVoice/Dial。

## 第一次使用

结束当前语音后，双击「授权圆盘.command」，在系统设置的隐私与安全性 → 辅助功能中允许 VibeVoice Dial。完全退出并重开 Ulanzi Studio，选择「VibeVoice 圆盘」。系统若要求允许打开本机事件文件，确认来源为上述安装目录。先按一次旋钮，慢转一格，按 X 取消。再次短按打开圆盘，转到目标后短按。只有成功识别到本次通话才记住选择。重启圆盘进程或重新登录即重置。

| AU05 原厂逻辑位置 | 使用方式 |
|---|---|
| 0_3 旋钮 | 按下打开、呼叫或通话内切换麦克风。菜单内旋转循环选择，菜单外调系统默认播放设备音量 |
| 0_0 语音键 | 空闲时重新选择，代替未证实的旋钮长按 |
| 0_1 确认键 | 同旋钮按下 |
| 0_2 X | 菜单内取消，通话内请求挂断，空闲忽略 |

菜单 18 秒后取消。拨号期间请等提示。麦克风只尝试明确命名的通话内开关，不改系统输入，不自动恢复。看到状态不明提示时请看助手界面。未通过圆盘发起的会话不接管。挂断后等约 2–3 秒再重拨。

Codex 对应本机 ChatGPT.app（com.openai.codex），优先使用唯一的“开始新的语音聊天”，没有唯一入口时沿用 Jarvis-start.app。只认主应用内“停止语音聊天”会话，单独 Spot 或 Skydive 不接管。Grok Bot 使用 GrokVoice 对应的 Grok-start/stop.app，请先打开主 Bot 聊天。Muse 使用原 Muse-start.app，需位于显示“呼叫助手”的聊天页。没有可靠按钮则由助手窗口处理。通话归属依据请求后 12 秒内出现的目标窗口和控件，连接期间避免同时手动拨号。

## 验证及恢复

编译 test.m 并链接 Foundation 检查状态转换。python3 smoke.py 使用独立文件类型和只记录序号的临时接收器。只读探测可运行 open -Wgn "VibeVoice Dial.app" --args --probe 并查看 probe.txt。live 为 -2 时未知，-1 为空闲，0、1、2 对应 Codex、Grok、Muse。命令行直接运行的权限可能与独立启动不同。

立即恢复请在 Studio 切回 ChatGPT-dots。要移走新增项，先切回原预设并完全退出 Studio，再从 Dial 目录运行 python3 install.py --remove，新增目录会搬到相邻的 removed- 开头的文件夹。手动取消辅助功能授权。原始备份在 ~/Library/Application Support/VibeVoice/backup-dial-20261220-230736。无需覆盖整套配置。
