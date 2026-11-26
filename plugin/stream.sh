#!/bin/bash
# macmon-menubar 采集守护进程：每秒采样一次 macmon，原子写入 state.json。
# 由 LaunchAgent（com.user.macmon-menu）常驻运行，KeepAlive 保证崩溃自拉起。
MACMON="${MACMON_BIN:-$HOME/.local/bin/macmon}"
command -v macmon >/dev/null 2>&1 && MACMON="$(command -v macmon)"
DIR="$HOME/Library/Application Support/macmon-menu"
mkdir -p "$DIR"
while true; do
  "$MACMON" pipe -i 1000 2>/dev/null | while IFS= read -r line; do
    case "$line" in \{*) ;; *) continue ;; esac
    printf '%s' "$line" > "$DIR/state.json.tmp" && mv -f "$DIR/state.json.tmp" "$DIR/state.json"
  done
  sleep 2
done
