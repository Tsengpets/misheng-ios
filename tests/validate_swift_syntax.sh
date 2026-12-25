#!/usr/bin/env bash
# S14: 对 Misheng/Sources/*.swift 与 Misheng/Views/*.swift 逐个 swiftc -parse，
# 汇总 OK/FAIL/SKIP(missing) 与完整错误行，写入 validation/swift-parse.log。
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
VAL_DIR="$REPO_ROOT/validation"
TOOLCHAIN="/home/user/swift-toolchain/usr/bin/swiftc"
LOG="$VAL_DIR/swift-parse.log"
TS="$(date '+%Y-%m-%d %H:%M:%S %Z')"

mkdir -p "$VAL_DIR"

: > "$LOG"
echo "== Swift parse 语法校验 ==" >> "$LOG"
echo "时间: $TS" >> "$LOG"
echo "工具链: $TOOLCHAIN" >> "$LOG"
"$TOOLCHAIN" --version 2>&1 | head -2 >> "$LOG"
echo "" >> "$LOG"

ok=0; fail=0; skip=0
declare -a FAIL_FILES=()
declare -a FAIL_DETAIL=()

check_dir() {
    local rel="$1"
    local dir="$REPO_ROOT/$rel"
    echo "## 目录 $rel" >> "$LOG"
    if [ ! -d "$dir" ]; then
        echo "SKIP(missing dir): $dir" >> "$LOG"
        skip=$((skip + 1))
        return
    fi
    shopt -s nullglob
    local files=("$dir"/*.swift)
    shopt -u nullglob
    if [ ${#files[@]} -eq 0 ]; then
        echo "SKIP(empty dir): $dir" >> "$LOG"
        skip=$((skip + 1))
        return
    fi
    for f in "${files[@]}"; do
        local out rc
        out="$("$TOOLCHAIN" -parse -swift-version 5 "$f" 2>&1)"
        rc=$?
        local relf="${f#$REPO_ROOT/}"
        if [ "$rc" -eq 0 ]; then
            echo "OK    $relf" >> "$LOG"
            ok=$((ok + 1))
        else
            echo "FAIL  $relf (rc=$rc)" >> "$LOG"
            FAIL_FILES+=("$relf")
            # 提取错误/警告关键行（error: 行 + 上下文）
            local errs
            errs="$(echo "$out" | grep -E "error:|warning:" || true)"
            [ -z "$errs" ] && errs="$(echo "$out" | head -5)"
            FAIL_DETAIL+=("$relf"$'\n'"$errs")
            fail=$((fail + 1))
        fi
    done
    echo "" >> "$LOG"
}

check_dir "Misheng/Sources"
check_dir "Misheng/Views"

echo "== 汇总 ==" >> "$LOG"
echo "OK=$ok FAIL=$fail SKIP=$skip" >> "$LOG"

if [ "$fail" -gt 0 ]; then
    echo "" >> "$LOG"
    echo "== 语法错误清单（FAIL） ==" >> "$LOG"
    for detail in "${FAIL_DETAIL[@]}"; do
        echo "---" >> "$LOG"
        echo "$detail" >> "$LOG"
    done
fi

echo "OK=$ok FAIL=$fail SKIP=$skip"
[ "$fail" -eq 0 ]
