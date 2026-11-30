#!/usr/bin/env bash
# 批量验收：用上游自带 CLI 逐篇导出已授权的飞书文档，并用 verify-export.sh 逐篇验证。
#
# 用法：
#   ./scripts/run-acceptance.sh              # 跑 .local/test-docs.md 里的 doc-01~06
#   ./scripts/run-acceptance.sh doc-01 doc-03 # 只跑指定编号
#
# 输入（本机私有，不进 GitHub）：.local/test-docs.md
# 输出（本机私有，不进 GitHub）：
#   .local/exports/<文档标题>/   每篇文档的 .md + images/
#   .local/acceptance-logs/      每篇的 CLI stdout/stderr
#   .local/acceptance-results.md 汇总表
#
# 前提：Chrome 已加载 LarkSnap 扩展、已登录飞书。
#   CLI 不是独立下载器——它自动拉起本机 daemon（127.0.0.1:19925，空闲 30 分钟自退），
#   扩展作为 WebSocket 客户端连上 daemon，由扩展执行真正的导出。
#   本脚本不注册 LaunchAgent、不改 ZCode 全局配置。
#
# 退出码：0 = 全部成功且验证通过；1 = 有失败项（详见汇总表）

set -uo pipefail # 不用 -e：单篇失败要继续跑完并汇总

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

FETCH="$REPO_ROOT/skills/larksnap-fetch/scripts/fetch.mjs"
MANIFEST="$REPO_ROOT/.local/test-docs.md"
EXPORT_ROOT="$REPO_ROOT/.local/exports"
LOG_DIR="$REPO_ROOT/.local/acceptance-logs"
RESULTS="$REPO_ROOT/.local/acceptance-results.md"

if [ ! -f "$FETCH" ]; then
	echo "!! 找不到上游 CLI：$FETCH" >&2
	exit 1
fi
if [ ! -f "$MANIFEST" ]; then
	echo "!! 找不到本机私有样本清单：$MANIFEST" >&2
	echo "   请先把已授权文档链接写入该文件（表格列：编号 | 类型 | 说明 | 链接）" >&2
	exit 1
fi

mkdir -p "$EXPORT_ROOT" "$LOG_DIR"

WANTED=("$@")
if [ "${#WANTED[@]}" -eq 0 ]; then
	WANTED=()
	declare -A SEEN=()
	while IFS= read -r line; do
		case "$line" in
		'| doc-'*)
			id="$(printf '%s\n' "$line" | awk -F'|' '{gsub(/ /,"",$2); print $2}')"
			if [ -n "$id" ] && [ -z "${SEEN[$id]:-}" ]; then
				SEEN[$id]=1
				WANTED+=("$id")
			fi
			;;
		esac
	done <"$MANIFEST"
fi

if [ "${#WANTED[@]}" -eq 0 ]; then
	echo "!! 没有找到待跑的文档编号" >&2
	exit 1
fi

{
	echo "# 批量验收结果（$(date '+%Y-%m-%d %H:%M:%S %z')）"
	echo ""
	echo "| 编号 | CLI 退出码 | verify-export | 备注 |"
	echo "|---|---|---|---|"
} >"$RESULTS"

FAIL=0
for id in "${WANTED[@]}"; do
	url="$(awk -F'|' -v id="$id" '$2 ~ id {gsub(/^ +| +$/, "", $5); print $5; exit}' "$MANIFEST")"
	if ! printf '%s' "$url" | grep -q '^https\?://'; then
		echo "!! $id 没有有效链接，跳过"
		printf '| %s | SKIP | SKIP | 无链接 |  |\n' "$id" >>"$RESULTS"
		FAIL=$((FAIL + 1))
		continue
	fi

	echo "==> [$id] 导出中：$url"
	log="$LOG_DIR/${id}.log"
	set +e
	stdout="$(node "$FETCH" "$url" "$EXPORT_ROOT" --format md 2>"$log")"
	rc=$?
	set -e
	printf '%s\n' "$stdout" >>"$log"

	folder="$(printf '%s\n' "$stdout" | sed -n 's/^✓ 已导出到 //p' | head -1)"
	note=""
	if [ "$rc" -ne 0 ]; then
		note="$(tail -1 "$log")"
		printf '| %s | %s | NOT RUN | %s |\n' "$id" "$rc" "$note" >>"$RESULTS"
		echo "    [$id] 失败（exit=$rc）：$note"
		FAIL=$((FAIL + 1))
		continue
	fi

	# 上游把翻页截断等警示打成 stdout 行，记录进汇总备注（不静默丢弃）
	warn="$(printf '%s\n' "$stdout" | grep -v '^✓ 已导出到' | grep -v '^   -' | tr '\n' ' ' | cut -c1-120)"

	set +e
	vout="$(./scripts/verify-export.sh "$folder" 2>&1)"
	vrc=$?
	printf '%s\n' "$vout" >"$LOG_DIR/${id}.verify.log"
	if [ "$vrc" -eq 0 ]; then
		vlabel="PASS"
	else
		vlabel="FAIL(exit=$vrc)"
		FAIL=$((FAIL + 1))
	fi
	printf '| %s | %s | %s | %s |\n' "$id" "$rc" "$vlabel" "$warn" >>"$RESULTS"
	echo "    [$id] 导出 OK，验证 $vlabel，目录：$folder"
done

echo ""
echo "==> 汇总已写入 $RESULTS"
cat "$RESULTS"
if [ "$FAIL" -gt 0 ]; then
	echo "==> 有 $FAIL 项失败，详见上面汇总与 .local/acceptance-logs/"
	exit 1
fi
echo "==> 全部导出并验证通过"
