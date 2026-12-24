# VibeVoice Dial（Ulanzi AU05 六目标 3D 流体语音圆盘 · 单应用独立版）

**只需 1 个 `.app`（`/Applications/VibeVoice Dial.app`）**，通过 macOS `IOKit HID` 直连 **Ulanzi（优篮子）AU05 Vibe Key**，**无需 `Ulanzi Studio`、无需 `GrokVoice.app` / `VibeVoice.app` / 任何额外启动器**，一键操控 6 大 AI 语音助手并支持**通话中旋钮光环呼吸灯**与**实时电量显示**。

![VibeVoice Dial Overview](docs/overview-au05.png)

## 宣传演示

- **高清宣传视频（19 秒，无声 MP4）**：[demo.mp4](https://github.com/ClearWei/vibe-voice-dial/releases/download/v11.4/demo.mp4)（仓库内 `docs/demo.mp4`）
- **高清动态预览（960px / 15fps / 256 色）**：

![VibeVoice Dial Demo](docs/demo-hq.gif)

## v11.4 重大升级：真正「一个 App 搞定一切」+ 健壮性加固与自检

- **单一应用（`/Applications/VibeVoice Dial.app`）**：彻底合并移除旧版 `GrokVoice.app`、`VibeVoice.app` 以及 8 个 AppleScript 启动器，直接装进 `/Applications/`，系统「辅助功能」一眼可见；内置**单实例防重保护**，杜绝双进程抢 HID。
- **纯 GPU 零回读 60fps 流体圆盘（`dial/Panel.h`）**：基于 `CAMetalLayer` 渲染 3D 流体云，关闭后空闲 CPU `0.0%`；修复挂断提示条（Toast）未消失时立刻按旋钮导致圆盘未展开的瞬态切换缺陷。
- **直连 AU05 HID，摆脱 `Ulanzi Studio`（`dial/AU05HID.h`）**：
  - 直连 `0xFFF1:0x00DD`（`0xFFFC` 通道，Report ID `0x55`，TEA 加密），退出 `Ulanzi Studio` 后 1~2 秒自动握手接管全部 6 个硬件输入，退出应用时自动 `hand_back` 交还控制权。
  - **25ms 串行写入节流 + 6 秒心跳看门狗 + 唤醒重同步 + 按键上升沿去重**，解决 2.4GHz 接收器丢包与重复触发问题。
  - 若你仍同时开着 `Ulanzi Studio`，会自动切到**兼容模式**（不抢按键，仍提供电量显示）。
- **通话中旋钮光环常亮/呼吸灯修复**：将 `LED[3]` 的 `work_time` 设为 `255`（持续常亮，不再 10 秒自动熄灭；仅硬件 5 分钟无操作进入省电待机后按任意键唤醒），通话自动切呼吸、挂断恢复常亮。
- **内置 `--selftest` 自检与自动化测试**：支持 `Dial --selftest` 及 `dial/qa_check.sh` 离线状态机、TEA 加解密、按键去重一键校验。
- **实时电量与菜单栏控制中心（`✦`）**：查看 AU05 连接模式与电量、打开圆盘、开关通话呼吸灯、跳转辅助功能授权、一键切换开机自启（支持崩溃自恢复）。

## 一键安装（macOS，无需 Xcode）

### 方式一：终端一行命令（推荐）

```bash
curl -fsSL https://raw.githubusercontent.com/ClearWei/vibe-voice-dial/main/installer/install.sh | bash
```

### 方式二：下载 Release 安装包双击安装

1. 前往 [Releases](https://github.com/ClearWei/vibe-voice-dial/releases/latest) 下载 `VibeVoice-Dial-Installer-v11.4-macOS.zip`。
2. 解压后双击 **`一键安装.command`**，会自动把 **`VibeVoice Dial.app`** 装进 `/Applications/` 并高亮打开。
3. 在「系统设置 → 隐私与安全性 → 辅助功能」勾选 **`VibeVoice Dial.app`**。
4. 退出 `Ulanzi Studio`（若有运行），按 AU05 旋钮即可直接呼出圆盘！

> *如需为 Jarvis 指定自定义 ChatGPT Dot 链接，可在 `~/.config/vibe-voice-dial/config.json` 写入 `{"jarvisUrl": "https://chatgpt.com/dots?id=你的ID"}`；公开仓库与安装包不包含任何个人 ID。*

### 卸载

双击安装包里的 `一键卸载还原.command`，或执行 `python3 installer/setup.py --uninstall`。

## 支持的 6 个语音助手

| 索引 | 目标 | 主题光色 | 说明 |
|---:|---|---|---|
| 0 | Codex | 薄荷青 | ChatGPT 主窗口独立语音（内置原生调用） |
| 1 | Jarvis | 粉紫 | ChatGPT Dot / Jarvis 窗口语音（内置原生调用） |
| 2 | Skydive | 电光青 | Skydive 语音会话联动（内置原生调用） |
| 3 | Grok Bot | 暖橙 | Grok Bot 聚焦回车快通道挂断（内置原生调用） |
| 4 | Muse | 薰衣草紫 | 麦克风确认弹框自动衔接（内置原生调用） |
| 5 | Antigravity | 亮蓝 | Metal 3D 光池精准锁定图标（内置原生调用） |

## 实机渲染预览

| Codex | Jarvis | Skydive |
| :---: | :---: | :---: |
| ![Codex](docs/screenshots/preview_0_codex.png) | ![Jarvis](docs/screenshots/preview_1_jarvis.png) | ![Skydive](docs/screenshots/preview_2_skydive.png) |
| **Grok Bot** | **Muse** | **Antigravity** |
| ![Grok Bot](docs/screenshots/preview_3_grok.png) | ![Muse](docs/screenshots/preview_4_muse.png) | ![Antigravity](docs/screenshots/preview_5_ag.png) |

## 硬件与按键联动（Ulanzi AU05 Vibe Key）

适配硬件：**[Ulanzi AU05 Vibe Key](https://www.ulanzi.com/products/au05-vibe-key-ai-voice-input-keypad-i018)**（`11.2 × 3.0 × 2.8 cm`，约 `84 g`，CNC 铝合金竖握机身，1 枚大尺寸可按压旋钮 + 3 枚竖排热插拔机械键 + 顶部麦克风 + 暖黄背光环 + 磁吸背板 + USB-C 无线接收器）。

| 实机正视图（带暖黄背光环） | 搭配 Mac 键盘旋钮操作 |
| :---: | :---: |
| <img src="docs/au05-hero.webp" width="320" alt="Ulanzi AU05 Vibe Key 实机图"> | <img src="docs/au05-knob.webp" width="320" alt="Ulanzi AU05 Vibe Key 旋钮操作图"> |

> *说明：本项目为非官方开源工具，与 Ulanzi 及上述各 AI 助手品牌无隶属关系；以上硬件产品图来自 [Ulanzi 官网](https://www.ulanzi.com/products/au05-vibe-key-ai-voice-input-keypad-i018)，版权归 Ulanzi 所有，仅作适配硬件说明展示。*

| 物理按键 | 空闲 / 圆盘展开 | 通话中 |
|---|---|---|
| 旋钮（旋转） | 展开时循环切换 6 个目标；空闲时调系统音量 | 调系统音量 |
| 旋钮（按下） | 展开圆盘 / 确认呼叫 | 一键切换静音 / 恢复 |
| 语音键 | 呼出圆盘 | 一键切换静音 / 恢复 |
| 对号键 | 确认呼叫 / 处理确认弹框 | 确认弹框（绝不误触静音） |
| X 键 | 取消并关闭圆盘 | 一键挂断 |

*(注：机身侧边 `POWER` 键为硬件电源键，不在协议可重映射范围内。)*

## 隐私与脱敏说明

本公开仓库与 Release 安装包已通过文本与二进制双重扫描，**不包含**：
- 原机 AU05 设备 UUID / 序列号
- 本机用户路径 `/Users/...`
- 任何预编译个人 AppleScript 启动器或 `VibeVoice.app`（不含个人 ChatGPT Dots ID）

## 目录结构

```text
dial/         Objective-C / Metal / IOKit HID 源码（含 AU05HID.h）、单元测试 test.m
dial-tests/   离线识别与状态机测试套件
au05-keylab/  AU05 按键事件实验室工具
installer/    单应用跨机一键安装脚本 (install.sh / setup.py / .command)
docs/         宣传视频、高清 GIF、总览海报与六目标实机渲染截图
```

## 从源码编译（需要 Xcode Command Line Tools）

```bash
cd dial
./qa_check.sh
```

## License

[MIT License](LICENSE) © 2026 ClearWei
