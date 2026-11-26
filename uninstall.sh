#!/bin/bash
# macmon-menubar 卸载脚本（SwiftBar 本体与 macmon 不会被删除）
set -e
LABEL="com.user.macmon-menu"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -f "$HOME/SwiftBar/macmon.1s.sh"
rm -rf "$HOME/Library/Application Support/macmon-menu"
osascript -e 'tell application "System Events" to delete login item "SwiftBar"' 2>/dev/null || true

echo "✅ 已卸载。如需删除 SwiftBar 本体: rm -rf /Applications/SwiftBar.app"
