#!/usr/bin/env bash
# 安全同步上游更新，产出候选版本（integration 分支），全程不 force push。
#
# 分支模型：
#   main        纯上游镜像，只允许 fast-forward 同步 upstream/main
#   personal    个人分支：上游提交 + 个人补丁（维护脚本 / 文档）
#   integration 临时分支：新上游 + 个人补丁的候选版本，用于构建测试与真实文档验收
#
# 用法：
#   ./scripts/update-upstream.sh              # 准备候选版本并跑构建测试，然后停下等你验收
#   ./scripts/update-upstream.sh --confirm    # 你确认候选版本通过真实文档验收后，才合并进 personal 并打 tag
#
# 安全约束（脚本强制执行）：
#   - 工作区必须干净
#   - main 与 origin/main 必须一致，且不含任何上游没有的提交（保持纯镜像）
#   - main 只做 fast-forward；personal 只做普通合并提交；任何阶段都不 force push
#   - cherry-pick 冲突 / 构建测试失败 → 立即停止，保留现场，不强行覆盖
#
# 退出码：0 = 成功；1 = 前置检查失败；2 = cherry-pick 冲突；3 = 构建/测试失败

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="https://github.com/AmbroseX/larksnap.git"
PERSONAL_BRANCH="personal"
INTEGRATION_BRANCH="integration"

CONFIRM=0
for arg in "$@"; do
	case "$arg" in
	--confirm) CONFIRM=1 ;;
	*)
		echo "!! 未知参数：$arg" >&2
		exit 1
		;;
	esac
done

die() {
	echo "!! $*" >&2
	exit 1
}

# ---------- 前置检查 ----------

if ! git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1; then
	git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
fi

if [ -n "$(git status --porcelain)" ]; then
	die "工作区有未提交改动，请先 commit 或 stash 后再运行"
fi

CURRENT_BRANCH="$(git branch --show-current)"
echo "==> 当前分支：$CURRENT_BRANCH"

for b in main "$PERSONAL_BRANCH"; do
	git rev-parse --verify "$b" >/dev/null 2>&1 || die "缺少 $b 分支"
done

if [ "$CURRENT_BRANCH" = "$INTEGRATION_BRANCH" ]; then
	die "请从 main 或 personal 分支运行，不要站在 integration 上跑"
fi

echo "==> 抓取 origin 与上游..."
git fetch origin --tags --prune
git fetch "$UPSTREAM_REMOTE" --tags --prune

# main 必须与 origin/main 一致（不允许本地独有的 main 提交）
if [ "$(git rev-parse main)" != "$(git rev-parse origin/main)" ]; then
	die "本地 main 与 origin/main 不一致；main 是纯上游镜像，不应有本地提交，请人工检查"
fi

# main 必须是纯镜像：不能包含上游没有的提交
EXTRA_ON_MAIN="$(git log --oneline --no-decorate "$UPSTREAM_REMOTE/main..main")"
if [ -n "$EXTRA_ON_MAIN" ]; then
	echo "!! main 包含上游没有的提交（违反纯镜像约束）：" >&2
	printf '%s\n' "$EXTRA_ON_MAIN" >&2
	die "请人工清理 main 后再继续"
fi

# ---------- 1. fast-forward main 到上游 ----------

if git merge-base --is-ancestor main "$UPSTREAM_REMOTE/main"; then
	PREV_MAIN="$(git rev-parse main)"
	git checkout main
	if ! git merge --ff-only "$UPSTREAM_REMOTE/main" >/dev/null 2>&1; then
		git checkout "$CURRENT_BRANCH" || true
		die "main fast-forward 失败（非快进？），已停止"
	fi
	if [ "$(git rev-parse main)" != "$PREV_MAIN" ]; then
		echo "==> main 已快进到上游：$(git rev-parse --short main)"
		if ! git push origin main; then
			git reset --hard "$PREV_MAIN"
			die "推送 main 失败，已回退本地 main；请检查网络/权限后重试"
		fi
	else
		echo "==> main 已是最新，无需快进"
	fi
else
	die "上游 main 不是本地 main 的后裔（历史被重写？），请人工检查"
fi

UPSTREAM_VERSION="$(git show "$UPSTREAM_REMOTE/main:package.json" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
[ -z "$UPSTREAM_VERSION" ] && UPSTREAM_VERSION="unknown"
echo "==> 上游版本：$UPSTREAM_VERSION"

# ---------- 2. 收集个人补丁 ----------
# 个人补丁 = personal 分支上、上游不可达的提交（排除上游历史后剩余的部分）

PATCH_SHAS_ARR=()
while IFS= read -r sha; do
	[ -z "$sha" ] && continue
	PATCH_SHAS_ARR+=("$sha")
done < <(comm -13 \
	<(git rev-list "$UPSTREAM_REMOTE/main" | sort) \
	<(git rev-list "$PERSONAL_BRANCH" | sort))

ORDERED_ARR=()
if [ "${#PATCH_SHAS_ARR[@]}" -gt 0 ]; then
	# 按提交时间正序排列，保证 cherry-pick 依赖顺序
	while IFS= read -r sha; do
		[ -z "$sha" ] && continue
		ORDERED_ARR+=("$sha")
	done < <(git rev-list --reverse --topo-order --no-walk "${PATCH_SHAS_ARR[@]}")
	echo "==> 个人补丁（将按时间正序 cherry-pick 到 integration）："
	for sha in "${ORDERED_ARR[@]}"; do
		echo "  $(git log -1 --oneline "$sha")"
	done
else
	echo "==> personal 分支没有个人补丁（纯上游），无需 cherry-pick"
fi

# ---------- 3. 创建/重置 integration 分支 ----------

if git show-ref --verify --quiet "refs/heads/$INTEGRATION_BRANCH"; then
	STRAY="$(git log --oneline --no-decorate "$UPSTREAM_REMOTE/main..$INTEGRATION_BRANCH")"
	if [ -n "$STRAY" ]; then
		die "integration 分支存在且带有额外提交（可能是上次未完成的集成），请人工处理后再运行"
	fi
	git branch -f "$INTEGRATION_BRANCH" "$UPSTREAM_REMOTE/main"
else
	git branch "$INTEGRATION_BRANCH" "$UPSTREAM_REMOTE/main"
fi
git checkout "$INTEGRATION_BRANCH"
echo "==> integration 分支基于上游 $UPSTREAM_VERSION 重建"

# ---------- 4. cherry-pick 个人补丁 ----------

if [ "${#ORDERED_ARR[@]}" -gt 0 ]; then
	if ! git cherry-pick "${ORDERED_ARR[@]}" >/dev/null 2>&1; then
		echo "!! cherry-pick 冲突，已中止。冲突文件：" >&2
		git diff --name-only --diff-filter=U >&2 || true
		git cherry-pick --abort || true
		echo "!! integration 已回退到干净的上游基线。请人工解决冲突后重试。" >&2
		exit 2
	fi
	echo "==> 个人补丁已应用到 integration"
fi

# ---------- 5. 构建测试 ----------

echo "==> 安装依赖（npm ci）..."
npm ci
echo "==> 类型检查..."
npm run typecheck
echo "==> 单元测试..."
npm test
echo "==> 生产构建..."
npm run build

echo ""
echo "==> 候选版本已就绪（integration 分支）："
echo "    上游版本    : $UPSTREAM_VERSION"
echo "    上游 commit : $(git rev-parse "$UPSTREAM_REMOTE/main")"
echo "    集成 commit : $(git rev-parse --short HEAD)"
echo "    构建产物    : dist/"

if [ "$CONFIRM" -ne 1 ]; then
	echo ""
	echo "==> 下一步（必须人工完成）："
	echo "  1. 用本候选版本安装扩展，对你有权下载的真实飞书文档做验收（重点：图片完整性/清晰度/离线可用）"
	echo "  2. 验收通过后，再运行：./scripts/update-upstream.sh --confirm"
	echo "  3. 未经验证禁止合并；本阶段不会改动 personal 分支"
	git checkout "$CURRENT_BRANCH"
	exit 0
fi

# ---------- 6. 确认后合并进 personal ----------

echo "==> 合并上游进入 personal（--no-ff 普通合并，不 force push）..."
git checkout "$PERSONAL_BRANCH"
if git merge-base --is-ancestor "$UPSTREAM_REMOTE/main" "$PERSONAL_BRANCH"; then
	echo "==> personal 已包含该上游版本，跳过合并"
else
	if ! git merge --no-ff "$UPSTREAM_REMOTE/main" -m "chore: 合并上游 $UPSTREAM_VERSION ($(git rev-parse --short "$UPSTREAM_REMOTE/main"))"; then
		die "合并进 personal 失败，请用 git status 检查现场并人工处理"
	fi
fi

SEQ=1
while git rev-parse "personal-v${UPSTREAM_VERSION}-${SEQ}" >/dev/null 2>&1; do
	SEQ=$((SEQ + 1))
done
TAG="personal-v${UPSTREAM_VERSION}-${SEQ}"
git tag -a "$TAG" -m "个人版本 $TAG：上游 $UPSTREAM_VERSION ($(git rev-parse --short "$UPSTREAM_REMOTE/main")) + 个人补丁 @ $(git rev-parse --short "$PERSONAL_BRANCH")"
echo "==> 已打标签：$TAG"

if ! git push origin "$PERSONAL_BRANCH" --follow-tags; then
	die "推送 personal 失败；tag 与合并已在本地，请检查网络后重试"
fi

git branch -D "$INTEGRATION_BRANCH" >/dev/null 2>&1 || true
echo ""
echo "==> 完成：personal 已更新到 $TAG"
echo "    记得在 TEST_REPORT.md 记录本次上游版本、commit SHA 与验收结论"
echo "    然后运行 ./scripts/build-personal.sh 生成本地安装包"
