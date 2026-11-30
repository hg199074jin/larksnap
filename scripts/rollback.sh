#!/usr/bin/env bash
# 版本回滚：恢复到上一个已验收的个人版本并重建 dist。
#
# 用法：
#   ./scripts/rollback.sh --list                 # 列出所有个人版本 tag（新→旧）
#   ./scripts/rollback.sh --status               # 当前所在版本
#   ./scripts/rollback.sh --previous             # 回滚到上一个版本并重建
#   ./scripts/rollback.sh --to personal-v0.5.9-1 # 回滚到指定版本
#   ./scripts/rollback.sh --previous --skip-install   # 跳过 npm ci
#
# 说明：
#   - 回滚 = 检出旧 tag + 重新构建，不删除任何分支或 tag
#   - 回滚后仓库处于 detached HEAD，用完执行 git checkout personal 回到个人分支
#   - 本脚本不碰 main（纯上游镜像），也不 force push

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PERSONAL_BRANCH="personal"
SKIP_INSTALL=0
ACTION=""
TARGET_TAG=""
while [ $# -gt 0 ]; do
	case "$1" in
	--list | --status | --previous)
		ACTION="${1#--}"
		shift
		;;
	--to)
		[ $# -ge 2 ] || {
			echo "!! --to 后需要跟 tag 名" >&2
			exit 1
		}
		ACTION="to"
		TARGET_TAG="$2"
		shift 2
		;;
	--skip-install)
		SKIP_INSTALL=1
		shift
		;;
	*)
		echo "!! 未知参数：$1" >&2
		exit 1
		;;
	esac
done

list_tags() {
	git tag -l 'personal-v*' --sort=-v:refname
}

current_tag() {
	git describe --tags --match 'personal-v*' --abbrev=0 2>/dev/null || echo ""
}

case "$ACTION" in
list)
	echo "==> 个人版本 tag（新→旧）："
	tags="$(list_tags)"
	if [ -z "$tags" ]; then
		echo "  （还没有打过 personal-v* tag）"
	else
		printf '%s\n' "$tags" | while IFS= read -r t; do
			cur="$(current_tag)"
			marker=""
			[ "$t" = "$cur" ] && marker="  <== 当前"
			echo "  $t  $(git log -1 --format='%ad' --date=short "$t" 2>/dev/null)$marker"
		done
	fi
	exit 0
	;;
status)
	cur="$(current_tag)"
	echo "==> 当前 commit : $(git rev-parse --short HEAD) ($(git branch --show-current || echo 'detached'))"
	if [ -n "$cur" ]; then
		echo "==> 当前版本 tag: $cur"
	else
		echo "==> 当前不在任何 personal-v* tag 上"
	fi
	exit 0
	;;
previous)
	cur="$(current_tag)"
	tags="$(list_tags)"
	[ -z "$tags" ] && {
		echo "!! 没有可回滚的 personal-v* tag" >&2
		exit 1
	}
	if [ -z "$cur" ]; then
		TARGET_TAG="$(printf '%s\n' "$tags" | head -1)"
		echo "==> 当前无版本 tag，回滚到最新 tag：$TARGET_TAG"
	else
		TARGET_TAG="$(printf '%s\n' "$tags" | grep -A1 -x "$cur" | tail -1 || true)"
		if [ -z "$TARGET_TAG" ] || [ "$TARGET_TAG" = "$cur" ]; then
			echo "!! $cur 已经是最旧的个人版本，没有更早的可回滚" >&2
			exit 1
		fi
	fi
	;;
to)
	[ -n "$TARGET_TAG" ] || {
		echo "!! --to 需要 tag 名" >&2
		exit 1
	}
	git rev-parse --verify "refs/tags/$TARGET_TAG" >/dev/null 2>&1 || {
		echo "!! tag 不存在：$TARGET_TAG（用 --list 查看可用版本）" >&2
		exit 1
	}
	;;
"")
	echo "用法：$0 --list | --status | --previous | --to <tag> [--skip-install]" >&2
	exit 1
	;;
esac

if [ -n "$(git status --porcelain)" ]; then
	echo "!! 工作区有未提交改动，请先 commit 或 stash" >&2
	exit 1
fi

echo "==> 回滚到 $TARGET_TAG ..."
git checkout "refs/tags/$TARGET_TAG" 2>/dev/null

if [ "$SKIP_INSTALL" -eq 0 ]; then
	echo "==> 安装依赖（npm ci）..."
	npm ci
fi

echo "==> 生产构建..."
npm run build

if [ ! -f dist/manifest.json ]; then
	echo "!! dist/manifest.json 不存在，构建失败" >&2
	exit 1
fi

echo ""
echo "==> 回滚完成：$TARGET_TAG"
echo "    版本信息 : $(sed -n 's/.*\"version\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p' dist/manifest.json | head -1)"
echo "    commit   : $(git rev-parse --short HEAD)"
echo ""
echo "==> 下一步："
echo "  1. 打开 chrome://extensions，找到 LarkSnap 点「刷新」（或重新加载 dist/）"
echo "  2. 在飞书文档页验证导出功能正常"
echo "  3. 用完执行 git checkout $PERSONAL_BRANCH 回到个人分支"
