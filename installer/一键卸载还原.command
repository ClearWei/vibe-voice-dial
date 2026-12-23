#!/bin/zsh
cd "$(dirname "$0")"
python3 ./setup.py --uninstall
echo ""
read -k 1 "?按任意键关闭窗口..."
