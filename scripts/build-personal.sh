#!/usr/bin/env bash
# 构建个人使用版本（在 personal 分支上运行），产物在 dist/。
#
# 用法：
#   ./scripts/build-personal.sh                  # 完整构建：npm ci + 类型检查 + 测试 + 生产构建
#   ./scripts/build-personal.sh --skip-install   # 跳过 npm ci（依赖没变时更快）
#
# 约束：
#   - 默认只允许在 personal 分支上构建（main 是纯上游镜像，不承载个人版本）
#   - 任何一步失败立即停止，不产出半成品
#   - 构建信息写入 dist/BUILD_INFO.txt（dist 已在 .gitignore，不会进仓库）

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PERSONAL_BRANCH="personal"
SKIP_INSTALL=0
for arg in "$@"; do
	case "$arg" in
	--skip-install) SKIP_INSTALL=1 ;;
	*)
		echo "!! 未知参数：$arg" >&2
		exit 1
		;;
	esac
done

CURRENT_BRANCH="$(git branch --show-current)"
if [ "$CURRENT_BRANCH" != "$PERSONAL_BRANCH" ]; then
	echo "!! 当前在 $CURRENT_BRANCH 分支；个人版本请在 $PERSONAL_BRANCH 分支构建" >&2
	echo "   （如需在其他分支试构建，请先确认这是临时试验）" >&2
	exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
	echo "!! 工作区有未提交改动，请先 commit 或 stash" >&2
	exit 1
fi

if [ "$SKIP_INSTALL" -eq 0 ]; then
	echo "==> 安装依赖（npm ci，保证可复现）..."
	npm ci
else
	echo "==> 跳过依赖安装（--skip-install）"
fi

echo "==> 类型检查..."
npm run typecheck

echo "==> 单元测试..."
npm test

echo "==> 生产构建..."
npm run build

# ---------- 校验产物 ----------

if [ ! -f dist/manifest.json ]; then
	echo "!! dist/manifest.json 不存在，构建产物不完整" >&2
	exit 1
fi

PKG_VERSION="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' package.json | head -1)"
MANIFEST_VERSION="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' dist/manifest.json | head -1)"
if [ "$PKG_VERSION" != "$MANIFEST_VERSION" ]; then
	echo "!! 版本不一致：package.json=$PKG_VERSION dist/manifest.json=$MANIFEST_VERSION" >&2
	exit 1
fi

UPSTREAM_BASE="$(git merge-base HEAD upstream/main 2>/dev/null || echo unknown)"
BUILD_INFO="dist/BUILD_INFO.txt"
{
	echo "构建时间      : $(date '+%Y-%m-%d %H:%M:%S %z')"
	echo "分支          : $CURRENT_BRANCH"
	echo "个人版本 commit: $(git rev-parse HEAD)"
	echo "上游基线 commit: $UPSTREAM_BASE"
	echo "上游基线版本   : $(git show "$UPSTREAM_BASE:package.json" 2>/dev/null | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1 || echo unknown)"
	echo "扩展版本      : $PKG_VERSION"
	echo "Node.js       : $(node --version)"
	echo "npm           : $(npm --version)"
} >"$BUILD_INFO"

echo ""
echo "==> 构建完成："
cat "$BUILD_INFO"
echo ""
echo "==> 安装步骤见 INSTALL_MAC.md（chrome://extensions → 开发者模式 → 加载已解压的扩展程序 → 选择 dist/）"
echo "==> 装好后可按 INSTALL_MAC.md 关闭匿名使用统计"
