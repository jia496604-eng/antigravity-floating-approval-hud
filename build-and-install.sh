#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_NAME="floating-approval-hud"
PLUGIN_DIR="$HOME/.gemini/config/plugins/$PLUGIN_NAME"

echo "1) 编译原生 macOS 悬浮审批窗 (Swift)..."
if ! command -v swiftc >/dev/null 2>&1; then
  echo "❌ 未检测到 swiftc，请先运行: xcode-select --install"
  exit 1
fi
mkdir -p "$SCRIPT_DIR/build"
swiftc -O \
  -framework AppKit \
  -framework CoreGraphics \
  -framework SwiftUI \
  -framework Foundation \
  "$SCRIPT_DIR/Sources/main.swift" \
  -o "$SCRIPT_DIR/build/approval-hud"

echo "2) 安装为独立 Antigravity 插件（不修改你现有的任何配置文件）..."
mkdir -p "$PLUGIN_DIR/bin"
cp "$SCRIPT_DIR/build/approval-hud" "$PLUGIN_DIR/bin/approval-hud"
chmod +x "$PLUGIN_DIR/bin/approval-hud"
cp "$SCRIPT_DIR/plugin-template/plugin.json" "$PLUGIN_DIR/plugin.json"
cp "$SCRIPT_DIR/plugin-template/hooks.json" "$PLUGIN_DIR/hooks.json"

# 保留用户可能修改过的配置，首次安装时写入默认配置
if [ ! -f "$PLUGIN_DIR/hud-config.json" ]; then
  cp "$SCRIPT_DIR/config/hud-config.json" "$PLUGIN_DIR/hud-config.json"
fi

# 同时把卸载脚本复制进插件目录，方便随时一键卸载
cp "$SCRIPT_DIR/uninstall.sh" "$PLUGIN_DIR/uninstall.sh"
chmod +x "$PLUGIN_DIR/uninstall.sh"

echo ""
echo "✅ 安装完成！"
echo "   插件路径: $PLUGIN_DIR"
echo "   测试弹窗: \"$PLUGIN_DIR/bin/approval-hud\" --demo"
echo "   一键卸载: \"$SCRIPT_DIR/uninstall.sh\""
