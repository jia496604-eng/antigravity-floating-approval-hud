#!/bin/bash
set -euo pipefail

PLUGIN_DIR="$HOME/.gemini/config/plugins/floating-approval-hud"

echo "正在移除 Antigravity 顶部悬浮审批插件..."

if [ -d "$PLUGIN_DIR" ]; then
  rm -rf "$PLUGIN_DIR"
  echo "✅ 已删除插件目录: $PLUGIN_DIR"
else
  echo "ℹ️ 插件目录不存在（可能已卸载）: $PLUGIN_DIR"
fi

echo ""
echo "🎉 已完全恢复原样！"
echo "   - 本插件未修改过你的 config.json、mcp_config.json 或任何系统设置"
echo "   - 也没有安装任何开机自启项 / 后台守护进程"
echo "   - Antigravity 下一轮对话即可恢复默认行为（若 UI 仍显示插件列表，重启 Antigravity 即可刷新）"
