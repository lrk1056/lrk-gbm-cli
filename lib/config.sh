#!/usr/bin/env bash
#
# lib/config.sh - 配置管理
#
# 管理全局配置：主分支检测、全局变量初始化
#

set -euo pipefail

# ============================================================
# 全局变量
# ============================================================
TODAY=$(date +%Y-%m-%d)

# ============================================================
# 主分支检测
# ============================================================

# 检测主分支名称
# 优先级：环境变量 > 自动检测 > 默认值
detect_main_branch() {
    # 1. 环境变量优先
    if [[ -n "${GBM_MAIN_BRANCH:-}" ]]; then
        echo "$GBM_MAIN_BRANCH"
        return
    fi

    # 2. 自动检测（从 origin/HEAD）
    local default_branch
    default_branch=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||')
    if [[ -n "$default_branch" ]]; then
        echo "$default_branch"
        return
    fi

    # 3. 尝试从远程分支中推断（检查常见名称）
    local common_names=("main" "master" "release" "develop")
    for name in "${common_names[@]}"; do
        if git show-ref --verify --quiet "refs/remotes/origin/$name" 2>/dev/null; then
            echo "$name"
            return
        fi
    done

    # 4. 默认值
    echo "main"
}

# 初始化主分支
MAIN_BRANCH=$(detect_main_branch)
