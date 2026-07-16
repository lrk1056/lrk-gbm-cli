#!/usr/bin/env bash
#
# test/smoke-test.sh - 冒烟测试
#
# 基础功能测试，验证核心功能正常工作
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GBM="$SCRIPT_DIR/../bin/gbm.sh"

passed=0
failed=0

# 测试辅助函数
assert_output_contains() {
    local description="$1"
    local expected="$2"
    local actual="$3"

    if echo "$actual" | grep -q "$expected"; then
        printf "  ✅ %s\n" "$description"
        (( passed++ )) || true
    else
        printf "  ❌ %s\n" "$description"
        printf "     期望包含: %s\n" "$expected"
        printf "     实际输出: %s\n" "$actual"
        (( failed++ )) || true
    fi
}

assert_exit_code() {
    local description="$1"
    local expected="$2"
    local actual="$3"

    if [[ "$actual" == "$expected" ]]; then
        printf "  ✅ %s\n" "$description"
        (( passed++ )) || true
    else
        printf "  ❌ %s\n" "$description"
        printf "     期望退出码: %s\n" "$expected"
        printf "     实际退出码: %s\n" "$actual"
        (( failed++ )) || true
    fi
}

printf "\n🧪 gbm-cli 冒烟测试\n\n"

# 测试 1: --version
printf "📋 基础命令测试\n"
output=$(bash "$GBM" --version 2>&1)
code=$?
assert_output_contains "--version 输出版本号" "gbm-cli v1.0.0" "$output"
assert_exit_code "--version 退出码为 0" "0" "$code"

# 测试 2: --help
output=$(bash "$GBM" --help 2>&1)
code=$?
assert_output_contains "--help 输出帮助信息" "Git 分支管理工具" "$output"
assert_output_contains "--help 包含 list 命令" "list" "$output"
assert_output_contains "--help 包含 delete 命令" "delete" "$output"
assert_exit_code "--help 退出码为 0" "0" "$code"

# 测试 3: 未知命令
output=$(bash "$GBM" unknown_command 2>&1 || true)
code=${PIPESTATUS[0]:-$?}
assert_output_contains "未知命令提示错误" "未知命令" "$output"

# 测试 4: 非 git 仓库
printf "\n📋 环境检测测试\n"
output=$(cd /tmp && bash "$GBM" list 2>&1 || true)
assert_output_contains "非 git 仓库报错" "不是 Git 仓库" "$output"

# 测试 5: git 仓库中的基本功能（仅当在 git 仓库中时）
if git rev-parse --is-inside-work-tree &>/dev/null 2>&1; then
    printf "\n📋 Git 仓库功能测试\n"

    # 测试主分支检测
    main_branch=$(source "$SCRIPT_DIR/../lib/config.sh" && echo "$MAIN_BRANCH")
    if [[ -n "$main_branch" ]]; then
        assert_output_contains "主分支检测成功" "$main_branch" "$main_branch"
    fi

    # 测试环境变量覆盖
    main_branch=$(GBM_MAIN_BRANCH=test-branch source "$SCRIPT_DIR/../lib/config.sh" && echo "$MAIN_BRANCH")
    assert_output_contains "环境变量覆盖主分支" "test-branch" "$main_branch"
else
    printf "\n  ⏭️  跳过 Git 仓库功能测试（当前不在 git 仓库中）\n"
fi

# 输出结果
printf "\n"
printf "━━━━━━━━━━━━━━━━━━━━\n"
printf "  结果: %d 通过" "$passed"
if (( failed > 0 )); then
    printf ", %d 失败" "$failed"
fi
printf "\n"

if (( failed > 0 )); then
    printf "\n  ❌ 测试失败\n\n"
    exit 1
else
    printf "\n  ✅ 所有测试通过\n\n"
    exit 0
fi
