# VibeVoice Dial（Ulanzi AU05 六目标 3D 流体语音圆盘 · 单应用独立版）

**只需 1 个 `.app`（`/Applications/VibeVoice Dial.app`）**，通过 macOS `IOKit HID` 直连 **Ulanzi（优篮子）AU05 Vibe Key**，**无需 `Ulanzi Studio`、无需 `GrokVoice.app` / `VibeVoice.app` / 任何额外启动器**，一键操控 6 大 AI 语音助手并支持**通话中旋钮光环呼吸灯**与**实时电量显示**。

![VibeVoice Dial Overview](docs/overview-au05.png)

## 宣传演示

- **高清宣传视频（19 秒，无声 MP4）**：[demo.mp4](https://github.com/ClearWei/vibe-voice-dial/releases/download/v12.0/demo.mp4)（仓库内 `docs/demo.mp4`）
- **高清动态预览（960px / 15fps / 256 色）**：

![VibeVoice Dial Demo](docs/demo-hq.gif)

## v12.0 重大升级：跨机零折腾全兼容通用版（Apple Silicon + Intel）

- **Universal 2 双架构通用应用（`/Applications/VibeVoice Dial.app`）**：同时原生支持 **Apple Silicon (`arm64`) 与 Intel (`x86_64`)** 全系 MacBook Pro / Mac mini / Mac Studio，彻底告别跨机架构不兼容。
- **零折腾辅助功能与内置「环境与权限自检向导」（`dial/SetupWizard.h`）**：
  - **圆盘呼出与音量调节彻底免权限**：即使尚未勾选辅助功能，按 AU05 旋钮或快捷键 **`⌃⌥Space`** 也能立即弹出 580×580 3D 流体圆盘并旋转切换。
  - **自动清理覆盖升级后的失效签名（`tccutil reset`）**：解决 macOS 自签名升级后「辅助功能开关看着是蓝色、实际已失效」的老大难问题；安装脚本自动重置失效记录，向导内也提供**「修复开关失效（一键重置旧签名）」**按钮，勾选后实时变绿生效、无需重启应用。
- **自动排解 `Ulanzi Studio` 后台抢占（跨机“按完没反应”头号元凶）**：
  - 在没有旧版圆盘配置的新电脑上，安装程序会自动退出后台独占 AU05 的 `Ulanzi Studio`；运行中若检测到抢占，菜单栏 `✦` 与向导均提供**「一键退出 Ulanzi Studio 并接管」**。
  - 兼容全版本 macOS 复合 USB/USB-C Hub 的 `0xFFFC` 通道匹配，并实时追踪无线机身开关机链路（`0x06 0x03 0x0A`），后开 AU05 电源也能秒级重接管。
- **6 大语音助手跨机全面兼容加固（`dial/AX.h` / `CallScan.h` / `JarvisPanel.h`）**：
  - **动态多路径 + 多 Bundle ID 发现**：自动兼容 `/Applications`、`~/Applications`、`Codex.app`（`com.openai.codex`）与标准 `ChatGPT.app`（`com.openai.chat`），未安装的应用清晰提示绝不假死。
  - **多窗口与超深 DOM 容错隔离**：支持 **Antigravity / ChatGPT 同时开多个工作区窗口**（自动定位当前主窗口）、支持 70+ 层深层对话 DOM、跳过悬浮气泡子窗口，单个应用异常绝不拖累全局。
  - **修复新版 `ChatGPT` 窗口标题与 `ChatGPT Dot (Jarvis)` 未读消息角标（`Dot, N unread messages`）识别**。
- **支持全局键盘快捷键 `⌃⌥Space`（`Ctrl + Option + Space`）**：不插 AU05 也能在笔记本外出时随时呼出 3D 流体圆盘（零输入监控权限、空闲 CPU `0.0%`）。

## 一键安装（macOS，无需 Xcode）

### 方式一：终端一行命令（推荐）

```bash
curl -fsSL https://raw.githubusercontent.com/ClearWei/vibe-voice-dial/main/installer/install.sh | bash
```

### 方式二：下载 Release 安装包双击安装

1. 前往 [Releases](https://github.com/ClearWei/vibe-voice-dial/releases/latest) 下载 `VibeVoice-Dial-Installer-v12.0-macOS.zip`。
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
