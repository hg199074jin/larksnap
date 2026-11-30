#!/usr/bin/env bash
# 检查上游（AmbroseX/larksnap）是否发布了新提交或新 Release。
#
# 用法：
#   ./scripts/check-upstream.sh            # 只检查，不改动任何分支
#
# 退出码：
#   0 = 本地已与上游同步（没有新东西）
#   1 = 上游有新提交或新 Release（需要评估更新）
#   2 = 检查过程失败（网络 / remote 配置问题）
#
# 说明：本脚本只读上游信息并对比本地 main，不会创建、修改或推送任何分支。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="https://github.com/AmbroseX/larksnap.git"

# 确保 upstream remote 存在（克隆时通常已配置；缺失则补上）
if ! git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1; then
	echo "==> 未找到 $UPSTREAM_REMOTE remote，自动添加：$UPSTREAM_URL"
	git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
fi

echo "==> 抓取上游提交与标签（$UPSTREAM_REMOTE）..."
if ! git fetch "$UPSTREAM_REMOTE" --tags --prune; then
	echo "!! 抓取上游失败：请检查网络后重试" >&2
	exit 2
fi

if ! git rev-parse --verify "$UPSTREAM_REMOTE/main" >/dev/null 2>&1; then
	echo "!! 上游没有 main 分支，仓库结构可能已变化" >&2
	exit 2
fi

LOCAL_MAIN="$(git rev-parse main)"
UPSTREAM_MAIN="$(git rev-parse "$UPSTREAM_REMOTE/main")"
echo "==> 本地 main  : $LOCAL_MAIN"
echo "==> 上游 main  : $UPSTREAM_MAIN"

NEW_COMMITS="$(git log --oneline --no-decorate "main..$UPSTREAM_REMOTE/main")"

# 上游已发布、但本地 main 还没包含的 tag（即潜在可更新版本）
NEW_TAGS=""
while IFS= read -r tag; do
	[ -z "$tag" ] && continue
	if ! git merge-base --is-ancestor "$tag^{commit}" main 2>/dev/null; then
		NEW_TAGS+="$tag"$'\n'
	fi
done < <(git tag --sort=-creatordate)

if [ -z "$NEW_COMMITS" ] && [ -z "$NEW_TAGS" ]; then
	echo "==> 已是最新：本地 main 与上游一致，没有新提交或新 Release。"
	exit 0
fi

echo ""
echo "==> 发现上游更新："

if [ -n "$NEW_TAGS" ]; then
	echo "--- 新 Release ---"
	printf '%s' "$NEW_TAGS" | while IFS= read -r tag; do
		[ -z "$tag" ] && continue
		tag_date="$(git log -1 --format=%ad --date=short "$tag^{commit}" 2>/dev/null || echo '?')"
		echo "  $tag  ($tag_date)"
	done
fi

if [ -n "$NEW_COMMITS" ]; then
	echo "--- 新提交（main..upstream/main，最多显示 20 条）---"
	printf '%s\n' "$NEW_COMMITS" | head -20 | while IFS= read -r line; do
		echo "  $line"
	done
	count="$(printf '%s\n' "$NEW_COMMITS" | wc -l | tr -d ' ')"
	echo "  共 $count 个新提交"
fi

echo ""
echo "==> 建议下一步："
echo "  1. 阅读上面提交对应的更新日志（GitHub Releases / commit message）"
echo "  2. 识别是否涉及飞书接口、图片下载、导出格式、浏览器权限的变化"
echo "  3. 确认后运行 ./scripts/update-upstream.sh 做隔离集成与构建测试"

exit 1
