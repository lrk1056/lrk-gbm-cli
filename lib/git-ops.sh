#!/usr/bin/env bash
#
# lib/git-ops.sh - Git 操作
#
# 提供 Git 分支相关的操作函数
#

set -euo pipefail

# ============================================================
# 分支查询
# ============================================================

# 获取已合并到主分支的远程分支列表
get_merged_branches() {
    git branch -a --merged "$MAIN_BRANCH" 2>/dev/null \
        | grep 'remotes/origin/' \
        | grep -v 'HEAD' \
        | sed 's/^[* ]*//' \
        | sed 's|remotes/origin/||' \
        | sort
}

# 获取所有远程分支信息
# 输出格式: 分支名|创建日期|创建人|是否合并(yes/no)
get_remote_branch_info() {
    local merged_cache
    merged_cache=$(get_merged_branches)

    git for-each-ref --sort=creatordate \
        --format='%(refname:short)|%(creatordate:short)|%(authorname)' \
        refs/remotes/origin/ \
    | while IFS='|' read -r refname date author; do
        # 去掉 origin/ 前缀
        local branch_name="${refname#origin/}"
        # 跳过 HEAD 引用
        [[ "$branch_name" == "HEAD" ]] && continue

        if echo "$merged_cache" | grep -qx "$branch_name"; then
            echo "${branch_name}|${date}|${author}|yes"
        else
            echo "${branch_name}|${date}|${author}|no"
        fi
    done
}

# 获取所有本地分支信息
get_local_branch_info() {
    local merged_cache
    merged_cache=$(git branch --merged "$MAIN_BRANCH" 2>/dev/null | sed 's/^[* ]*//' | sort)

    git for-each-ref --sort=creatordate \
        --format='%(refname:short)|%(creatordate:short)|%(authorname)' \
        refs/heads/ \
    | while IFS='|' read -r branch_name date author; do
        if echo "$merged_cache" | grep -qx "$branch_name"; then
            echo "${branch_name}|${date}|${author}|yes"
        else
            echo "${branch_name}|${date}|${author}|no"
        fi
    done
}
