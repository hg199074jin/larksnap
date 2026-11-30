#!/usr/bin/env bash
# 导出结果验证工具：检查飞书文档导出目录（或 zip）的完整性。
#
# 用法：
#   ./scripts/verify-export.sh <导出目录或zip>            # 检查并打印报告
#   ./scripts/verify-export.sh <路径> --report out.md     # 同时把报告写入文件
#   MIN_EDGE=200 ./scripts/verify-export.sh <目录>        # 自定义缩略图判定阈值（默认 100px）
#
# 检查项：
#   1. Markdown 文件是否存在
#   2. Markdown 引用的图片是否都落盘、非空、魔术字节合法（png/jpeg/gif/webp/bmp/svg）
#   3. 图片是否仍是 http(s) 外链（外链 = 断网不可用）
#   4. 长边 <= MIN_EDGE 的图片（疑似误下缩略图）
#   5. zip 包完整性（unzip -t）
#   6. 汇总：总数 / 缺失 / 空文件 / 损坏 / 外链 / 疑似缩略图
#
# 退出码：0 = 全部通过；1 = 发现问题；2 = 用法或环境错误
#
# 说明：本工具只读导出产物，不修改任何文件，也不改动上游下载引擎。

set -euo pipefail

MIN_EDGE="${MIN_EDGE:-100}"

REPORT_FILE=""
TARGET=""
while [ $# -gt 0 ]; do
	case "$1" in
	--report)
		[ $# -ge 2 ] || {
			echo "!! --report 后需要跟文件路径" >&2
			exit 2
		}
		REPORT_FILE="$2"
		shift 2
		;;
	-h | --help)
		echo "用法：$0 <导出目录或zip> [--report <文件>]"
		exit 0
		;;
	*)
		if [ -n "$TARGET" ]; then
			echo "!! 只接受一个目标参数" >&2
			exit 2
		fi
		TARGET="$1"
		shift
		;;
	esac
done

if [ -z "$TARGET" ]; then
	echo "用法：$0 <导出目录或zip> [--report <文件>]" >&2
	exit 2
fi

WORK_DIR=""
CLEANUP=""
case "$TARGET" in
*.zip)
	if [ ! -f "$TARGET" ]; then
		echo "!! zip 文件不存在：$TARGET" >&2
		exit 2
	fi
	if ! command -v unzip >/dev/null 2>&1; then
		echo "!! 系统没有 unzip，无法检查 zip 包" >&2
		exit 2
	fi
	WORK_DIR="$(mktemp -d)"
	CLEANUP=1
	echo "==> zip 完整性检查（unzip -t）..."
	if ! unzip -qq -t "$TARGET" >/dev/null 2>&1; then
		echo "!! zip 包完整性检查失败：$TARGET" >&2
		exit 1
	fi
	echo "==> zip 完整性 OK，解压到临时目录检查内容..."
	unzip -qq "$TARGET" -d "$WORK_DIR"
	TARGET="$WORK_DIR"
	;;
*)
	if [ ! -d "$TARGET" ]; then
		echo "!! 目标不存在或不是目录/zip：$TARGET" >&2
		exit 2
	fi
	;;
esac

# shellcheck disable=SC2329  # 通过 trap ... EXIT 间接调用
cleanup() { if [ -n "$CLEANUP" ]; then rm -rf "$WORK_DIR"; fi; }
trap cleanup EXIT

TOTAL_MD=0
TOTAL_IMG=0
MISSING=0
EMPTY=0
CORRUPT=0
EXTERNAL=0
THUMB=0
INLINE=0
PROBLEMS=""

note_problem() { PROBLEMS+="$1"$'\n'; }

# 识别图片类型（按魔术字节）
img_kind() {
	local f="$1" hex
	hex="$(od -An -tx1 -N12 "$f" 2>/dev/null | tr -d ' \n')"
	case "$hex" in
	89504e470d0a1a0a*) echo "png" ;;
	ffd8ff*) echo "jpeg" ;;
	474946383761* | 474946383961*) echo "gif" ;;
	52494646*57456250*) echo "webp" ;;
	424d*) echo "bmp" ;;
	*)
		if head -c 512 "$f" 2>/dev/null | grep -qi '<svg\|<?xml'; then
			echo "svg"
		else
			echo "unknown"
		fi
		;;
	esac
}

# 从 file -b 输出里提取像素尺寸，如 "PNG image data, 1920 x 1080, ..."
img_dims() {
	file -b "$1" 2>/dev/null | sed -n 's/.*[, ] \([0-9]\+\) x \([0-9]\+\).*/\1 \2/p' | head -1
}

check_image_file() {
	# $1 = 图片引用，$2 = 引用它的 md 所在目录
	local rel="$1" md_dir="$2" full
	case "$rel" in
	http://* | https://*)
		EXTERNAL=$((EXTERNAL + 1))
		note_problem "外链图片（断网不可用）: $rel （来自 $md_dir）"
		return
		;;
	data:*)
		INLINE=$((INLINE + 1))
		return
		;;
	esac
	# 去掉 #fragment 与查询串
	local path="${rel%%[?#]*}"
	full="$md_dir/$path"
	TOTAL_IMG=$((TOTAL_IMG + 1))
	if [ ! -f "$full" ]; then
		MISSING=$((MISSING + 1))
		note_problem "图片缺失: $path （来自 $md_dir）"
		return
	fi
	if [ ! -s "$full" ]; then
		EMPTY=$((EMPTY + 1))
		note_problem "图片为空文件: $path"
		return
	fi
	local kind
	kind="$(img_kind "$full")"
	if [ "$kind" = "unknown" ]; then
		CORRUPT=$((CORRUPT + 1))
		note_problem "图片无法识别（疑似损坏）: $path"
		return
	fi
	local dims long_edge
	dims="$(img_dims "$full")"
	if [ -n "$dims" ]; then
		long_edge="$(printf '%s\n' "$dims" | awk '{print ($1>$2)?$1:$2}')"
		if [ -n "$long_edge" ] && [ "$long_edge" -le "$MIN_EDGE" ] 2>/dev/null; then
			THUMB=$((THUMB + 1))
			note_problem "疑似缩略图（长边 ${long_edge}px <= ${MIN_EDGE}px）: $path"
		fi
	fi
}

echo "==> 扫描导出目录：$TARGET"
echo ""

while IFS= read -r md; do
	TOTAL_MD=$((TOTAL_MD + 1))
	md_dir="$(dirname "$md")"
	# 提取 Markdown 行内图片引用：![alt](path)
	while IFS= read -r ref; do
		[ -z "$ref" ] && continue
		check_image_file "$ref" "$md_dir"
	done < <(sed -n 's/!\[[^]]*\](\([^)]*\))/\1/p' "$md" 2>/dev/null)
	# 提取 HTML <img src="...">
	while IFS= read -r ref; do
		[ -z "$ref" ] && continue
		check_image_file "$ref" "$md_dir"
	done < <(sed -n 's/.*<img[^>]*src="\([^"]*\)".*/\1/p' "$md" 2>/dev/null)
done < <(find "$TARGET" -type f -name '*.md' | sort)

# ---------- 报告 ----------

{
	echo "================ 导出验证报告 ================"
	echo "目标目录    : $TARGET"
	echo "Markdown 数 : $TOTAL_MD"
	echo "图片引用总数: $((TOTAL_IMG + EXTERNAL + INLINE))  （本地文件 $TOTAL_IMG / 外链 $EXTERNAL / 内联 data URI $INLINE）"
	echo ""
	echo "缺失         : $MISSING"
	echo "空文件       : $EMPTY"
	echo "损坏/无法识别 : $CORRUPT"
	echo "外链未本地化 : $EXTERNAL"
	echo "疑似缩略图   : $THUMB （阈值 MIN_EDGE=$MIN_EDGE）"
	echo ""
	if [ -n "$PROBLEMS" ]; then
		echo "---- 问题明细 ----"
		printf '%s' "$PROBLEMS"
	else
		echo "未发现问题。"
	fi
	echo "=============================================="
} | if [ -n "$REPORT_FILE" ]; then tee "$REPORT_FILE"; else cat; fi

if [ "$MISSING" -gt 0 ] || [ "$EMPTY" -gt 0 ] || [ "$CORRUPT" -gt 0 ] || [ "$EXTERNAL" -gt 0 ] || [ "$THUMB" -gt 0 ]; then
	exit 1
fi
if [ "$TOTAL_MD" -eq 0 ]; then
	echo "!! 目录下没有 Markdown 文件，确认这是导出目录吗？" >&2
	exit 2
fi
exit 0
