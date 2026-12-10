#!/usr/bin/env bash
# Двойной клик на Mac — запускает установщик Google Proxy
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOCAL_INSTALLER="${SCRIPT_DIR}/../install.sh"

if [[ -f "$LOCAL_INSTALLER" ]]; then
    bash "$LOCAL_INSTALLER"
else
    bash <(curl -fsSL "https://raw.githubusercontent.com/ritok1337/gemini-antigravity-proxy-macos/main/install.sh")
fi

echo ""
read -r -p "Нажмите Enter, чтобы закрыть это окно... " _
