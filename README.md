# VibeVoice Dial（Ulanzi AU05 六目标科幻语音圆盘）

基于 **macOS Metal 3D 体积流体着色器（Siri 风光云）** 的硬件联动语音启动器，配合 **Ulanzi（优篮子）AU05 Vibe Key**（3 颗机械键 + 1 颗可按压滚花旋钮 + USB-C 无线接收器）实现一键呼出、旋转切换、静音/恢复与挂断控制。

![VibeVoice Dial Overview](docs/overview-au05.png)

## 宣传演示

- **高清宣传视频（19 秒，含硬件联动 + 六目标轮转 + 一键安装）**：[`docs/demo.mp4`](docs/demo.mp4)（也可在 Release 附件中下载）
- **动态预览**：

![VibeVoice Dial Demo](docs/demo-hq.gif)

## 支持的 6 个语音助手

| 索引 | 目标 | 主题光色 | 说明 |
|---:|---|---|---|
| 0 | Codex | 薄荷青 | ChatGPT 主窗口独立语音 |
| 1 | Jarvis | 粉紫 | Dot 语音助手一键唤起 |
| 2 | Skydive | 电光青 | Skydive 语音会话联动 |
| 3 | Grok Bot | 暖橙 | Grok 聚焦回车快通道挂断 |
| 4 | Muse | 薰衣草紫 | 麦克风确认弹框自动衔接 |
| 5 | Antigravity | 亮蓝 | Metal 3D 光池精准锁定图标 |

## 实机渲染预览

| Codex | Jarvis | Skydive |
| :---: | :---: | :---: |
| ![Codex](docs/screenshots/preview_0_codex.png) | ![Jarvis](docs/screenshots/preview_1_jarvis.png) | ![Skydive](docs/screenshots/preview_2_skydive.png) |
| **Grok Bot** | **Muse** | **Antigravity** |
| ![Grok Bot](docs/screenshots/preview_3_grok.png) | ![Muse](docs/screenshots/preview_4_muse.png) | ![Antigravity](docs/screenshots/preview_5_ag.png) |

## 硬件与按键联动（Ulanzi AU05 Vibe Key）

适配硬件：**[Ulanzi AU05 Vibe Key](https://www.ulanzi.com/products/au05-vibe-key-ai-voice-input-keypad-i018)**（`11.2 × 3.0 × 2.8 cm`，约 `84 g`，CNC 铝合金竖握机身，1 枚大尺寸可按压旋钮 + 3 枚竖排热插拔机械键 + 顶部麦克风 + 底部 USB-C / 磁吸背板 + USB-C 无线接收器）。

| 实机正视图（带暖黄背光环） | 搭配 Mac 键盘旋钮操作 |
| :---: | :---: |
| <img src="docs/au05-hero.webp" width="320" alt="Ulanzi AU05 Vibe Key 实机图"> | <img src="docs/au05-knob.webp" width="320" alt="Ulanzi AU05 Vibe Key 旋钮操作图"> |

> *说明：本项目为非官方开源工具，与 Ulanzi 及上述各 AI 助手品牌无隶属关系；以上硬件产品图来自 [Ulanzi 官网](https://www.ulanzi.com/products/au05-vibe-key-ai-voice-input-keypad-i018)，版权归 Ulanzi 所有，仅作适配硬件说明展示。*

连接链路：**Ulanzi AU05** → USB-C 无线接收器 → **Ulanzi Studio**（`.vvdialau05` 文件事件） → **VibeVoice Dial**（Metal GPU 渲染 + Accessibility API 控制）

| AU05 逻辑位置 | 物理按键 | 空闲 / 圆盘展开 | 通话中 |
|---|---|---|---|
| `0_3` | 旋钮（旋转） | 展开时循环切换 6 个目标；空闲时调系统音量 | 调系统音量 |
| `0_3` | 旋钮（按下） | 展开圆盘 / 确认呼叫 | 一键切换静音 / 恢复 |
| `0_0` | 语音键 | 呼出圆盘 | 一键切换静音 / 恢复 |
| `0_1` | 对号键 | 确认呼叫 / 处理确认弹框 | 确认弹框（绝不误触静音） |
| `0_2` | X 键 | 取消并关闭圆盘 | 一键挂断 |

## 跨机一键安装（macOS，无需 Xcode）

### 方式一：终端一行命令（推荐）

确保另一台 Mac 已安装 **Ulanzi Studio** 并连接 **AU05**，然后运行：

```bash
curl -fsSL https://raw.githubusercontent.com/ClearWei/vibe-voice-dial/main/installer/install.sh | bash
```

### 方式二：下载 Release 安装包双击安装

1. 前往 [Releases](https://github.com/ClearWei/vibe-voice-dial/releases/latest) 下载 `VibeVoice-Dial-Installer-v10.3-macOS.zip`。
2. 解压后双击 **`一键安装.command`**。
3. 在自动打开的 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 `VibeVoice Dial`（及需要控制的助手应用）。
4. 完全退出并重新打开 **Ulanzi Studio**，切换到 **「VibeVoice 圆盘」** 预设即可使用。

### 卸载与还原

双击安装包里的 `一键卸载还原.command`，或执行：

```bash
python3 installer/setup.py --uninstall
```

## 核心特性与 v10.3 修复

- **Apple Silicon 原生 Metal 体积流体着色器**：`580×580` 实时 3D 球面折射与三层交错丝光（青蓝 / 靛紫 / 珍珠白），仅在圆盘可见时渲染，关闭后立即停帧归零（空闲 **0.0% CPU / GPU**）。
- **Y 轴反转修复（v10.3）**：修复了 `Panel.h` 片段着色器 `p` 坐标系与 AppKit `selAngle` Y 轴反向的 Bug，背景高亮光池现已严格逐帧锁定在当前选中图标正下方（零多圈漂移）。
- **Grok Bot 快通道挂断**：直接对挂断按钮走聚焦回车/空格快通道，失败后再兜底菜单与 `Grok-stop.app`。
- **Muse 确认弹框衔接**：主动呼叫 Muse 后识别麦克风确认弹窗并顺畅衔接。

## 隐私与脱敏说明

本公开仓库与 Release 安装包已完成脱敏检查，**不包含**任何以下信息：
- 原机 AU05 设备 UUID / 序列号（安装时由 `setup.py` 自动识别目标设备并写入）
- 本机用户路径 `/Users/...`（安装时自动替换为目标电脑的 `$HOME`）
- 预编译的个人 AppleScript 启动器（安装时自动在本机 `osacompile` 重新生成）
- 含个人 ChatGPT Dots ID URL 的 `VibeVoice.app` 二进制文件（如需 Jarvis / Muse / Skydive 专属启动器，请将你自己的 `VibeVoice.app` 放入 `~/Applications/`）

## 目录结构

```text
dial/         Objective-C / Metal 源码、单元测试 test.m、本地安装脚本
dial-tests/   离线识别与状态机测试套件
au05-keylab/  AU05 按键事件实验室工具
installer/    跨机一键安装脚本 (install.sh / setup.py / .command)
docs/         宣传视频、动态 GIF、总览海报与六目标实机渲染截图
```

## 从源码编译（需要 Xcode Command Line Tools）

```bash
cd dial
clang -O2 test.m -fobjc-arc -framework Foundation -o /tmp/vvdial-test && /tmp/vvdial-test
clang -O2 Dial.m -fobjc-arc -framework Cocoa -framework CoreAudio -framework Metal -framework QuartzCore -o /tmp/Dial
```

## License

[MIT License](LICENSE) © 2026 ClearWei
