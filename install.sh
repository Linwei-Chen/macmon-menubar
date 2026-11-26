#!/bin/bash
# macmon-menubar 一键安装脚本
# 用法: ./install.sh
set -e

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
BASE="$HOME/Library/Application Support/macmon-menu"
PLUGIN_DIR="$HOME/SwiftBar"
LABEL="com.user.macmon-menu"

echo "==> 检查依赖"
# 1) macmon
if ! command -v macmon >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/macmon" ]; then
  echo "缺少 macmon，请先安装: https://github.com/vladkens/macmon#installation"
  echo "  例如: curl -sL https://raw.githubusercontent.com/vladkens/macmon/main/install.sh | sh"
  exit 1
fi
echo "    macmon: $(macmon --version 2>/dev/null || echo ~/.local/bin/macmon)"

# 2) SwiftBar
if [ ! -d "/Applications/SwiftBar.app" ]; then
  echo "缺少 SwiftBar，请先下载安装: https://github.com/swiftbar/SwiftBar/releases"
  echo "  下载 zip 后用 ditto 解压到 /Applications（cp -R 会破坏签名）"
  exit 1
fi
echo "    SwiftBar: /Applications/SwiftBar.app"

# 3) 带 Pillow 的 Python（图片标题渲染用；没有也能跑，会降级为文本标题）
PY=""
for cand in python3 /usr/bin/python3 "$HOME/miniforge3/bin/python3" "$HOME/anaconda3/bin/python3"; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c "import PIL" 2>/dev/null; then
    PY="$(command -v "$cand")"; break
  fi
done
if [ -n "$PY" ]; then
  echo "    Python + Pillow: $PY"
else
  echo "    警告: 未找到带 Pillow 的 Python，标题将降级为 SwiftBar 文本双行（行距较大）。"
  echo "    建议: <你的python> -m pip install pillow"
  PY="$(command -v python3)"
fi

echo "==> 安装文件"
mkdir -p "$BASE" "$PLUGIN_DIR"
# 插件：复制并把 shebang 改写为检测到的 Python（SwiftBar 环境的 PATH 不含你的常用 Python）
cp "$REPO_DIR/plugin/macmon.1s.sh" "$PLUGIN_DIR/macmon.1s.sh"
sed -i '' "1s|.*|#!$PY|" "$PLUGIN_DIR/macmon.1s.sh"
chmod +x "$PLUGIN_DIR/macmon.1s.sh"
cp "$REPO_DIR/plugin/stream.sh" "$BASE/stream.sh"
chmod +x "$BASE/stream.sh"
echo "    插件: $PLUGIN_DIR/macmon.1s.sh"
echo "    采集: $BASE/stream.sh"

echo "==> 注册采集守护进程（开机自启）"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
cat > "$HOME/Library/LaunchAgents/$LABEL.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$BASE/stream.sh</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$BASE/stream.log</string>
  <key>StandardErrorPath</key><string>$BASE/stream.log</string>
</dict>
</plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/$LABEL.plist"
echo "    已启动，1 秒后 state.json 开始更新"

echo "==> 配置 SwiftBar 插件目录并启动"
# 注意：SwiftBar 的插件目录配置键是 PluginDirectory（不是 pluginDirectoryPath）
defaults write com.ameba.SwiftBar PluginDirectory -string "$PLUGIN_DIR"
# 登录自启（若已存在会报错，忽略即可）
osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"/Applications/SwiftBar.app\", hidden:true}" 2>/dev/null || true
open -a /Applications/SwiftBar.app

echo ""
echo "✅ 安装完成。菜单栏应出现 CPU/GPU 温度与功耗，每秒刷新。"
echo "   点开菜单栏文字 → 底部可自定义显示项；macmon 原版终端界面：运行 macmon"
