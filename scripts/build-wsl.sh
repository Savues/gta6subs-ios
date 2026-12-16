#!/usr/bin/env bash
# WSL/Linux 一轮出包：生成工程 → xtool 编译 → 注入图标 → 重新打包
#
#   bash scripts/build-wsl.sh
#
# 依赖：swift、xcodegen、xtool（且 SDK 已装）
set -euo pipefail

XTOOL="${XTOOL:-/root/xtool}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> 生成工程（project-linux.yml）"
rm -rf GTA6Subs.xcodeproj
xcodegen generate --spec project-linux.yml >/dev/null

echo "==> xtool 编译（限时 30 秒，超时视为异常）"
# 需要出网时用 proxychains4 -q 包一层
if ! timeout 30 "$XTOOL" dev build -c release --ipa; then
  echo "!! 构建超过 30 秒或失败，停止" >&2
  exit 1
fi

IPA="$ROOT/xtool/GTA6Subs.ipa"
WORK="$ROOT/xtool/.inject"
rm -rf "$WORK" && mkdir -p "$WORK"
unzip -q "$IPA" -d "$WORK"

echo "==> 注入图标"
python3 scripts/inject-assets.py "$WORK/Payload/GTA6Subs.app"

echo "==> 重新打包"
rm -f "$IPA"
(cd "$WORK" && zip -qry "$IPA" Payload)
rm -rf "$WORK"

echo "==> 完成：$IPA"
ls -lh "$IPA"
