#!/usr/bin/env bash
# verify-export.sh 的合成数据自测试。
#
# 用临时目录里的合成导出产物（包含故意植入的缺陷）验证检查工具本身：
#   - 好的导出 → 应通过（exit 0）
#   - 植入 缺失/空文件/损坏/外链/缩略图 的导出 → 应分别检出（exit 1）
#   - zip 包路径 → 应能解压检查
#   - 没有 Markdown 的目录 → 应报用法错误（exit 2）
#
# 用法：./scripts/tests/verify-export-selftest.sh
# 退出码：0 = 自测试全部通过；1 = 有断言失败

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERIFY="$REPO_ROOT/scripts/verify-export.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() {
	echo "  PASS: $1"
	PASS=$((PASS + 1))
}
bad() {
	echo "  FAIL: $1"
	FAIL=$((FAIL + 1))
}

check() {
	# check <退出码> <期望退出码> <描述>
	if [ "$1" -eq "$2" ]; then ok "$3（exit=$2）"; else bad "$3（exit=$1，期望 $2）"; fi
}

grep_ok() {
	# grep_ok <输出> <模式> <描述>
	if printf '%s' "$1" | grep -q "$2"; then ok "$3"; else bad "$3（输出中未找到：$2）"; fi
}

# 用 python3 生成合法 PNG（带真实 IHDR 尺寸）；没有 python3 时退化为只写魔术字节
gen_png() {
	local path="$1" w="$2" h="$3"
	if command -v python3 >/dev/null 2>&1; then
		python3 -c "
import zlib, struct, sys
w, h = $w, $h
def chunk(t, d):
    c = t + d
    return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
raw = b''.join(b'\x00' + b'\xff\x00\x00' * w for _ in range(h))
idat = zlib.compress(raw)
open(sys.argv[1], 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', idat) + chunk(b'IEND', b''))
" "$path"
	else
		printf '\x89PNG\r\n\x1a\n' >"$path"
	fi
}

gen_gif() {
	local path="$1"
	printf 'GIF89a\x10\x00\x10\x00\x80\x00\x00\xff\xff\xff\x00\x00\x00!\xf9\x04\x00\x00\x00\x00\x00,\x00\x00\x00\x00\x10\x00\x10\x00\x00\x02\x08\x84\x8f\xa9\xcb\xed\x0f\xa3\x9c\xb4\xdc\x11\x00;' >"$path"
}

# WebP：RIFF + 尺寸 + WEBP 标记（实测飞书导出会产生此格式，回归用例）
gen_webp() {
	local path="$1"
	printf 'RIFF\x1e\x00\x00\x00WEBPVP8 \x12\x00\x00\x00\x00\x00\x00\x00\x00\x00' >"$path"
}

echo "==> 用例 1：完整导出应通过"

GOOD="$TMP/good"
mkdir -p "$GOOD/images"
gen_png "$GOOD/images/aaa111.png" 800 600
gen_gif "$GOOD/images/bbb222.gif"
gen_webp "$GOOD/images/ccc333.webp"
cat >"$GOOD/doc.md" <<'MD'
# 测试文档

正文一段。

![图1](images/aaa111.png)

![图2](images/bbb222.gif)

![图3](images/ccc333.webp)
MD

set +e
OUT="$("$VERIFY" "$GOOD" 2>&1)"
rc=$?
set -e
check "$rc" 0 "完整导出"
grep_ok "$OUT" "未发现问题" "报告显示未发现问题"

echo "==> 用例 2：植入各类缺陷应全部检出"

BAD="$TMP/bad"
mkdir -p "$BAD/images"
gen_png "$BAD/images/aaa111.png" 800 600
gen_png "$BAD/images/bbb222.png" 800 600
: >"$BAD/images/ccc333.png"             # 空文件
gen_png "$BAD/images/tiny444.png" 32 32 # 疑似缩略图
printf '这不是图片，只是随机字节' >"$BAD/images/corrupt555.png"
cat >"$BAD/doc.md" <<'MD'
# 有缺陷的文档

![缺失的图](images/missing999.png)

![被写坏的图](images/bbb222.png)

![空文件](images/ccc333.png)

![外链图](https://example.com/pic.png)

![小图](images/tiny444.png)

![损坏的图](images/corrupt555.png)
MD

set +e
OUT="$("$VERIFY" "$BAD" 2>&1)"
rc=$?
set -e
check "$rc" 1 "缺陷导出"
grep_ok "$OUT" "图片缺失" "检出：图片缺失"
grep_ok "$OUT" "图片为空文件" "检出：空文件"
grep_ok "$OUT" "外链图片" "检出：外链未本地化"
grep_ok "$OUT" "疑似缩略图" "检出：疑似缩略图"
grep_ok "$OUT" "无法识别" "检出：损坏图片"

echo "==> 用例 3：zip 包应能解压检查"

ZIP_PATH="$TMP/good-export.zip"
(cd "$GOOD" && zip -qr "$ZIP_PATH" .)
set +e
OUT="$("$VERIFY" "$ZIP_PATH" 2>&1)"
rc=$?
set -e
check "$rc" 0 "zip 导出"
grep_ok "$OUT" "zip 完整性 OK" "zip 完整性检查执行"

echo "==> 用例 4：没有 Markdown 的目录应报错"

NOMD="$TMP/no-md"
mkdir -p "$NOMD"
echo "hello" >"$NOMD/readme.txt"
set +e
OUT="$("$VERIFY" "$NOMD" 2>&1)"
rc=$?
set -e
check "$rc" 2 "无 Markdown 目录"

echo "==> 用例 5：--report 应写出报告文件"

REPORT="$TMP/report.md"
set +e
"$VERIFY" "$BAD" --report "$REPORT" >/dev/null 2>&1
rc=$?
set -e
if [ "$rc" -eq 1 ] && [ -s "$REPORT" ]; then
	ok "--report 写出报告且退出码正确"
else
	bad "--report 失败（exit=$rc）"
fi

echo ""
echo "==> 自测试结果：PASS=$PASS FAIL=$FAIL"
if [ "$FAIL" -gt 0 ]; then
	exit 1
fi
echo "==> 全部通过"
