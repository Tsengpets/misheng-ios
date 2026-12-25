#!/usr/bin/env bash
# S14: 编译并运行 TrackMatcher 回归断言，结果写入 validation/matcher-tests.log
set -u
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SRC_DIR="$REPO_ROOT/Misheng/Sources"
VAL_DIR="$REPO_ROOT/validation"
TOOLCHAIN="/home/user/swift-toolchain/usr/bin/swiftc"
BIN="$(mktemp -t matcher-tests.XXXXXX)"
LOG="$VAL_DIR/matcher-tests.log"

mkdir -p "$VAL_DIR"

MODELS="$SRC_DIR/Models.swift"
MATCHER="$SRC_DIR/TrackMatcher.swift"
GROUPER="$SRC_DIR/SearchGrouper.swift"

EXTRA_FLAGS=()
SOURCES=("$MODELS" "$MATCHER" "$SCRIPT_DIR/main.swift")
if [ -f "$GROUPER" ]; then
    EXTRA_FLAGS+=("-D" "GROUPER")
    SOURCES+=("$GROUPER")
    echo "INFO: SearchGrouper.swift 存在，启用 GROUPER 条件编译"
else
    echo "INFO: SearchGrouper.swift 暂不存在，跳过 Grouper 分组用例"
fi

echo "== 编译 ==" | tee "$LOG"
echo "工具链: $TOOLCHAIN" | tee -a "$LOG"
"$TOOLCHAIN" --version 2>&1 | head -3 | tee -a "$LOG"

"$TOOLCHAIN" -swift-version 5 -O \
    "${EXTRA_FLAGS[@]}" \
    "${SOURCES[@]}" \
    -o "$BIN" 2>&1 | tee -a "$LOG"
COMPILE_RC=${PIPESTATUS[0]}
if [ "$COMPILE_RC" -ne 0 ]; then
    echo "COMPILE FAIL (rc=$COMPILE_RC)" | tee -a "$LOG"
    rm -f "$BIN"
    exit "$COMPILE_RC"
fi

echo "== 运行 ==" | tee -a "$LOG"
"$BIN" 2>&1 | tee -a "$LOG"
RUN_RC=${PIPESTATUS[0]}
rm -f "$BIN"

if [ "$RUN_RC" -ne 0 ]; then
    echo "TEST FAIL (rc=$RUN_RC)" | tee -a "$LOG"
    exit "$RUN_RC"
fi
echo "ALL PASS" | tee -a "$LOG"
exit 0
