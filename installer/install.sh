#!/usr/bin/env bash
set -euo pipefail

REPO="${VIBE_DIAL_REPO:-ClearWei/vibe-voice-dial}"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vibe-voice-dial.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "=== VibeVoice Dial (Ulanzi AU05) 一键安装 ==="

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "错误：此工具仅支持 macOS。" >&2
  exit 1
fi

ZIP_URL="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
  | /usr/bin/python3 -c '
import json, sys
data = json.load(sys.stdin)
for asset in data.get("assets", []):
    name = asset.get("name", "")
    if name.endswith(".zip"):
        print(asset["browser_download_url"])
        break
')"

if [[ -z "${ZIP_URL}" ]]; then
  echo "错误：未能从 GitHub Release 获取安装包地址（${REPO}）。" >&2
  exit 1
fi

echo "正在下载安装包: ${ZIP_URL}"
curl -fL "${ZIP_URL}" -o "${TMP_DIR}/installer.zip"

echo "正在解压..."
ditto -x -k "${TMP_DIR}/installer.zip" "${TMP_DIR}/extract"

SETUP_PY="$(find "${TMP_DIR}/extract" -maxdepth 3 -name setup.py | head -n 1)"
if [[ -z "${SETUP_PY}" ]]; then
  echo "错误：安装包内未找到 setup.py。" >&2
  exit 1
fi

echo "正在运行安装程序..."
/usr/bin/python3 "${SETUP_PY}" --install
