#!/usr/bin/env python3
"""VibeVoice Dial (Ulanzi AU05) One-Click Installer / Uninstaller for macOS."""
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PAYLOAD = HERE / "payload"
HOME = Path.home()
SUPPORT = HOME / "Library/Application Support"
VV_ROOT = SUPPORT / "VibeVoice"
DIAL_DIR = VV_ROOT / "Dial"
DIAL_APP = DIAL_DIR / "VibeVoice Dial.app"
USER_APPS = HOME / "Applications"
ULANZI_CFG = SUPPORT / "Ulanzi/UlanziDeck/Config/setting_source.json"
ULANZI_PROFILES = SUPPORT / "Ulanzi/UlanziDeck/ProfilesV2"
PROFILE_ID = "da41f300-1b56-4be4-831b-bf6310526efe.ulanziProfile"
PROFILE_DST = ULANZI_PROFILES / PROFILE_ID
LSREG = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
EVENTS = ["left", "right", "push", "menu", "cross", "confirm"]


def run(cmd, check=True):
    return subprocess.run(cmd, check=check)


def detect_au05_uuid():
    if not ULANZI_CFG.exists():
        return None
    try:
        cfg = json.loads(ULANZI_CFG.read_text(encoding="utf-8"))
        for dev in cfg.get("Devices", []):
            if dev.get("DeviceType") == "AU05" and dev.get("CurrentDevice"):
                return dev["CurrentDevice"]
        return cfg.get("CurrentDeviceType")
    except Exception:
        return None


def rewrite_profile_paths(profile_dir: Path, device_uuid: str | None):
    head_path = profile_dir / "manifest.json"
    head = json.loads(head_path.read_text(encoding="utf-8"))
    if device_uuid:
        head.setdefault("Device", {})["UUID"] = device_uuid
    head.pop("App", None)
    head_path.write_text(json.dumps(head, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    for page_manifest in profile_dir.glob("Profiles/*/manifest.json"):
        page_dir = page_manifest.parent
        data = json.loads(page_manifest.read_text(encoding="utf-8"))
        for ctrl in data.get("Controllers", []):
            actions = ctrl.get("Actions", {})
            for _key_id, action in actions.items():
                def fix_action(act):
                    if not isinstance(act, dict):
                        return
                    ap = act.get("ActionParam", {})
                    if isinstance(ap, dict):
                        p = ap.get("Path", "")
                        if p.endswith(".vvdialau05"):
                            ap["Path"] = str(DIAL_DIR / Path(p).name)
                        if isinstance(ap.get("Actions"), list):
                            for sub in ap["Actions"]:
                                fix_action(sub)
                    for vp in act.get("ViewParam", []):
                        if not isinstance(vp, dict):
                            continue
                        rel = vp.get("IconRel", "")
                        if rel:
                            vp["Icon"] = str(page_dir / rel)
                        elif "btn_actionTrigger.svg" in vp.get("Icon", ""):
                            vp["Icon"] = str(
                                SUPPORT
                                / "Ulanzi/UlanziDeck/System/Plugins/com.ulanzi.deck.keylogic/Images/btn_actionTrigger.svg"
                            )
                fix_action(action)
        page_manifest.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def install():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial (Ulanzi AU05 六目标科幻圆盘) 一键安装 ===")

    # 1. Stop old Dial instance
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    time.sleep(0.3)

    # 2. Backup existing Dial if present
    VV_ROOT.mkdir(parents=True, exist_ok=True)
    if DIAL_APP.exists():
        bk = VV_ROOT / f"backup-dial-{stamp}.disabled"
        shutil.move(str(DIAL_APP), str(bk))
        print(f"已备份旧版圆盘到: {bk}")

    # 3. Install VibeVoice Dial.app & 6 .vvdialau05 event files
    DIAL_DIR.mkdir(parents=True, exist_ok=True)
    shutil.copytree(PAYLOAD / "VibeVoice Dial.app", DIAL_APP, symlinks=True)
    subprocess.run(["xattr", "-dr", "com.apple.quarantine", str(DIAL_APP)], check=False)
    for ev in EVENTS:
        (DIAL_DIR / f"{ev}.vvdialau05").touch()

    # 4. Install bundled helper apps (skip existing to preserve TCC grants)
    USER_APPS.mkdir(parents=True, exist_ok=True)
    apps_dir = PAYLOAD / "apps"
    if apps_dir.exists():
        for app_src in apps_dir.glob("*.app"):
            dst = USER_APPS / app_src.name
            if not dst.exists():
                shutil.copytree(app_src, dst, symlinks=True)
                subprocess.run(["xattr", "-dr", "com.apple.quarantine", str(dst)], check=False)
                print(f"已安装辅助启动器: {dst}")

    if not (USER_APPS / "VibeVoice.app").exists():
        print("提示：公开版安装包未包含个人专属的 VibeVoice.app（以免泄露个人 ChatGPT Dots ID）。")
        print("      如需使用 Jarvis/Muse/Skydive 专属启动器，请将你自己的 VibeVoice.app 放入 ~/Applications/。")

    # Build portable launcher applets pointing to THIS Mac's $HOME/Applications
    launcher_specs = {
        "Grok-start.app": f'/usr/bin/open -gn "{USER_APPS}/GrokVoice.app" --args start',
        "Grok-stop.app": f'/usr/bin/open -gn "{USER_APPS}/GrokVoice.app" --args stop',
        "Jarvis-start.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Jarvis start',
        "Jarvis-stop.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Jarvis stop',
        "Muse-start.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Muse start',
        "Muse-stop.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Muse stop',
        "Skydive-start.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Skydive start',
        "Skydive-stop.app": f'/usr/bin/open -gn "{USER_APPS}/VibeVoice.app" --args Skydive stop',
    }
    for lname, shell_cmd in launcher_specs.items():
        dst = VV_ROOT / lname
        if not dst.exists():
            script = f'do shell script "{shell_cmd.replace(chr(34), chr(92) + chr(34))}"'
            subprocess.run(["osacompile", "-o", str(dst), "-e", script], check=True)

    # 5. Register LaunchServices
    run([LSREG, "-f", str(DIAL_APP)])
    print("已注册 .vvdialau05 事件文件关联。")

    # 6. Install Ulanzi Studio profile
    if ULANZI_PROFILES.exists():
        if PROFILE_DST.exists():
            bk_p = VV_ROOT / f"backup-ulanzi-profile-{stamp}"
            shutil.move(str(PROFILE_DST), str(bk_p))
            print(f"已备份旧版 Ulanzi 预设到: {bk_p}")
        shutil.copytree(PAYLOAD / "profile/VibeVoiceDial.ulanziProfile", PROFILE_DST, symlinks=True)
        dev_uuid = detect_au05_uuid()
        rewrite_profile_paths(PROFILE_DST, dev_uuid)
        print(f"已写入 Ulanzi「VibeVoice 圆盘」预设 (AU05 UUID: {dev_uuid or '未检测到，请重连设备并在 Studio 选择'})。")
        print("提示：若 Ulanzi Studio 正在运行，请完全退出后重新打开，并选择「VibeVoice 圆盘」预设。")
    else:
        print("未检测到 Ulanzi Studio 配置目录，请先安装并打开一次 Ulanzi Studio 后重新运行本安装器。")

    # 7. Launch VibeVoice Dial & open Accessibility settings
    subprocess.run(["open", "-g", str(DIAL_APP)], check=False)
    subprocess.run(["open", "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"], check=False)
    print("\n安装完成！最后一步：")
    print("1. 在刚打开的「辅助功能」设置里，允许 VibeVoice Dial（以及它需要控制的语音助手应用）。")
    print("2. 重启 Ulanzi Studio，切换到「VibeVoice 圆盘」即可使用！")


def uninstall():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    print("=== VibeVoice Dial 一键卸载还原 ===")
    subprocess.run(["pkill", "-f", "/VibeVoice Dial.app/Contents/MacOS/Dial"], check=False)
    bk = VV_ROOT / f"uninstalled-{stamp}"
    bk.mkdir(parents=True, exist_ok=True)
    if DIAL_DIR.exists():
        shutil.move(str(DIAL_DIR), str(bk / "Dial"))
    if PROFILE_DST.exists():
        shutil.move(str(PROFILE_DST), str(bk / PROFILE_ID))
    print(f"已安全移走圆盘程序与 Ulanzi 预设（备份保留在 {bk}）。")
    print("如 Ulanzi Studio 正在运行，请退出后重新打开即可恢复原预设。")


if __name__ == "__main__":
    if "--uninstall" in sys.argv:
        uninstall()
    else:
        install()
