#!/bin/sh
# 卸载 candy helper。用法：sudo ./scripts/uninstall.sh [--all]
# --all 同时删除 /Applications/CandyMac.app 与运行状态。
set -e

HELPER="/Library/PrivilegedHelperTools/com.rock339.candy.helper"
PLIST="/Library/LaunchDaemons/com.rock339.candy.helper.plist"
SOCKET="/var/run/com.rock339.candy.helper.sock"
STATE="/Library/Application Support/candy-mac"

if [ "$(id -u)" != "0" ]; then
  echo "请使用 sudo 运行" >&2
  exit 1
fi

/bin/launchctl bootout system/com.rock339.candy.helper >/dev/null 2>&1 || true
/bin/rm -f "$HELPER" "$PLIST" "$SOCKET"
/bin/rm -rf "$STATE"

if [ "${1:-}" = "--all" ]; then
  /bin/rm -rf /Applications/CandyMac.app
  echo "已删除 App 与运行状态"
else
  echo "已卸载辅助程序，保留 /Applications/CandyMac.app 与用户配置"
fi
