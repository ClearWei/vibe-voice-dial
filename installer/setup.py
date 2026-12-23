#!/usr/bin/env python3
"""VibeVoice Dial v11.2 — Single-App Standalone Installer for macOS (Ulanzi AU05)."""
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PAYLOAD = HERE / "payload"
APP_SRC = PAYLOAD / "VibeVoice Dial.app"
APP_DST = Path("/Applications/VibeVoice Dial.app")
OLD_APP = Path.home() / "Library/Application Support/VibeVoice/Dial/VibeVoice Dial.app"
BACKUP_ROOT = Path.home() / "Library/Application Support/VibeVoice/backups"


def install():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial v11.2（单应用独立版 · 无需 Ulanzi Studio）===")

    if not APP_SRC.exists():
        sys.exit(f"错误：未找到 {APP_SRC}")

    # Stop any running instance (old or new path)
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    time.sleep(0.3)

    # Backup existing /Applications/VibeVoice Dial.app if present
    if APP_DST.exists():
        BACKUP_ROOT.mkdir(parents=True, exist_ok=True)
        bk = BACKUP_ROOT / f"VibeVoice-Dial-{stamp}.app.bak"
        shutil.move(str(APP_DST), str(bk))
        print(f"已备份旧版到: {bk}")

    # Install single all-in-one app straight into /Applications/
    shutil.copytree(APP_SRC, APP_DST, symlinks=True)
    subprocess.run(["xattr", "-dr", "com.apple.quarantine", str(APP_DST)], check=False)
    print(f"已安装单应用: {APP_DST}")

    if OLD_APP.exists():
        print(f"提示：检测到旧版路径 {OLD_APP}，为避免重复运行，已停止旧进程；确认新版正常后可自行删除旧版目录。")

    # Launch the new app (shows ✦ in menu bar & connects to AU05 directly via HID)
    subprocess.run(["open", "-g", str(APP_DST)], check=False)
    subprocess.run(["open", "-R", str(APP_DST)], check=False)
    subprocess.run(["open", "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"], check=False)

    print("\n安装完成！只需要最后 2 步：")
    print("1. 在「系统设置 → 隐私与安全性 → 辅助功能」里勾选 /Applications/VibeVoice Dial.app（访达已帮你定位好，直接拖进去也行）。")
    print("2. 退出 Ulanzi Studio（如有运行），本应用会在 1~2 秒内自动直连 AU05 接管旋钮与按键，并在菜单栏显示 ✦ 图标与实时电量。")
    print("   （若你仍想同时开着 Ulanzi Studio，本应用会自动切到兼容模式，只提供电量显示与通话呼吸灯，不抢按键。）")


def uninstall():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial 一键卸载 ===")
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    la = Path.home() / "Library/LaunchAgents/local.clear.vibevoice.dial.plist"
    if la.exists():
        la.unlink()
    if APP_DST.exists():
        BACKUP_ROOT.mkdir(parents=True, exist_ok=True)
        bk = BACKUP_ROOT / f"uninstalled-{stamp}.app.bak"
        shutil.move(str(APP_DST), str(bk))
        print(f"已移除 /Applications/VibeVoice Dial.app（备份保留在 {bk}）。")
    else:
        print("未在 /Applications/ 找到 VibeVoice Dial.app。")


if __name__ == "__main__":
    if "--uninstall" in sys.argv:
        uninstall()
    else:
        install()
