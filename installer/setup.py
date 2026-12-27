#!/usr/bin/env python3
"""VibeVoice Dial v12.0 — Universal (Apple Silicon + Intel) Zero-Friction Installer for macOS."""
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PAYLOAD = HERE / "payload"
APP_SRC = PAYLOAD / "VibeVoice Dial.app"
APP_DST = Path("/Applications/VibeVoice Dial.app")
APP_BIN = APP_DST / "Contents/MacOS/Dial"
BUNDLE_ID = "local.clear.VibeVoice.dial.Dial"
OLD_APP = Path.home() / "Library/Application Support/VibeVoice/Dial/VibeVoice Dial.app"
BACKUP_ROOT = Path.home() / "Library/Application Support/VibeVoice/backups"


def has_legacy_ulanzi_profile() -> bool:
    profiles_dir = Path.home() / "Library/Application Support/Ulanzi/UlanziDeck/ProfilesV2"
    if not profiles_dir.exists():
        return False
    for mf in profiles_dir.glob("*.ulanziProfile/Profiles/*/manifest.json"):
        try:
            if "vvdialau05" in mf.read_text(errors="ignore"):
                return True
        except Exception:
            pass
    return False


def is_trusted() -> bool:
    if not APP_BIN.exists():
        return False
    res = subprocess.run([str(APP_BIN), "--probe"], capture_output=True, text=True, check=False)
    return "trusted=1" in (res.stdout or "")


def install():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial v12.0（Apple Silicon + Intel 通用全兼容版）===")

    if not APP_SRC.exists():
        sys.exit(f"错误：未找到 {APP_SRC}")

    # 1. Stop any running Dial instance (old or new path)
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    time.sleep(0.3)

    # 2. If Ulanzi Studio is running on a Mac without the legacy圆盘 profile, quit it so it doesn't silently block AU05 keys!
    if not has_legacy_ulanzi_profile():
        st = subprocess.run(["pgrep", "-f", "UlanziDeck|Ulanzi Studio"], capture_output=True, check=False)
        if st.returncode == 0:
            print("检测到后台正在运行 Ulanzi Studio（会独占 AU05 导致按键无反应），正在自动退出以交由 VibeVoice Dial 直连接管…")
            subprocess.run(["osascript", "-e", 'tell application "Ulanzi Studio" to quit'],
                           capture_output=True, check=False)
            time.sleep(0.5)
            subprocess.run(["pkill", "-x", "UlanziDeck"], check=False)

    # 3. Backup existing /Applications/VibeVoice Dial.app if present
    if APP_DST.exists():
        BACKUP_ROOT.mkdir(parents=True, exist_ok=True)
        bk = BACKUP_ROOT / f"VibeVoice-Dial-{stamp}.app.bak"
        shutil.move(str(APP_DST), str(bk))
        print(f"已备份旧版到: {bk}")

    # 4. Install Universal single app straight into /Applications/ and strip all macOS Gatekeeper quarantine flags
    subprocess.run(["xattr", "-cr", str(HERE)], check=False)
    shutil.copytree(APP_SRC, APP_DST, symlinks=True)
    subprocess.run(["xattr", "-cr", str(APP_DST)], check=False)
    print(f"已安装通用单应用: {APP_DST}")

    if OLD_APP.exists():
        print(f"提示：检测到旧版目录 {OLD_APP}，已自动停止旧进程（确认新版正常后可删除该旧目录）。")

    # 5. Enable LaunchAgent auto-start on login/reboot by default so reboots never lose the dial!
    la_dir = Path.home() / "Library/LaunchAgents"
    la_dir.mkdir(parents=True, exist_ok=True)
    la_plist = la_dir / "local.clear.vibevoice.dial.plist"
    la_plist.write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>local.clear.vibevoice.dial</string>
    <key>ProgramArguments</key>
    <array>
        <string>{APP_BIN}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ThrottleInterval</key>
    <integer>1</integer>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
""", encoding="utf-8")

    # 6. Auto-detect & repair stale macOS Accessibility TCC entry (fixes "switch looks ON after upgrade, actually invalid")
    if not is_trusted():
        print("正在自动清理可能失效的旧版辅助功能签名记录（tccutil reset），避免开关假开启…")
        subprocess.run(["/usr/bin/tccutil", "reset", "Accessibility", BUNDLE_ID], check=False)

    # 7. Launch VibeVoice Dial via launchd (or open fallback) — Setup Wizard opens automatically if needed!
    uid = str(subprocess.check_output(["id", "-u"], text=True).strip())
    subprocess.run(["launchctl", "bootout", f"gui/{uid}/local.clear.vibevoice.dial"],
                   capture_output=True, check=False)
    if subprocess.run(["launchctl", "bootstrap", f"gui/{uid}", str(la_plist)],
                      capture_output=True, check=False).returncode != 0:
        subprocess.run(["open", str(APP_DST)], check=False)

    print("\n✅ 安装完成！")
    print("- 若首次在新电脑使用，屏幕会自动弹出「VibeVoice Dial 环境与权限向导」：")
    print("  点一下「打开辅助功能并定位应用」把 VibeVoice Dial 勾上，向导会自动变绿生效，无需重启！")
    print("- 即使暂未插上 AU05 接收器，也可随时按键盘 Ctrl + Option + Space（⌃⌥Space）呼出 3D 流体圆盘测试。")


def uninstall():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial 一键卸载 ===")
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    la = Path.home() / "Library/LaunchAgents/local.clear.vibevoice.dial.plist"
    if la.exists():
        la.unlink()
    subprocess.run(["/usr/bin/tccutil", "reset", "Accessibility", BUNDLE_ID], check=False)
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
