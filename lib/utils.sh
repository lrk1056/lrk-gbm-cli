#!/usr/bin/env bash
#
# lib/utils.sh - 工具函数
#
# 提供通用的工具函数：字符串处理、时间计算、交互辅助
#

set -euo pipefail

# ============================================================
# 颜色定义
# ============================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# ============================================================
# 字符串处理
# ============================================================

# 获取字符串显示宽度（中文算2个字符宽度）
display_width() {
    local str="$1"
    local width=0
    local i
    for (( i=0; i<${#str}; i++ )); do
        local char="${str:$i:1}"
        local ord
        ord=$(printf '%d' "'$char" 2>/dev/null || echo 0)
        if (( ord > 127 )); then
            (( width += 2 ))
        else
            (( width += 1 ))
        fi
    done
    echo "$width"
}

# 将字符串填充到指定显示宽度
pad_to_width() {
    local str="$1"
    local target="$2"
    local actual
    actual=$(display_width "$str")
    local padding=$(( target - actual ))
    if (( padding > 0 )); then
        printf '%s%*s' "$str" "$padding" ''
    else
        printf '%s' "$str"
    fi
}

# ============================================================
# 时间处理
# ============================================================

# 计算距今时间描述
calc_age() {
    local date_str="$1"
    local target_date
    target_date=$(date -d "$date_str" +%s 2>/dev/null || date -j -f "%Y-%m-%d" "$date_str" +%s 2>/dev/null)
    local today_date
    today_date=$(date -d "$TODAY" +%s 2>/dev/null || date -j -f "%Y-%m-%d" "$TODAY" +%s 2>/dev/null)
    local diff_seconds=$(( today_date - target_date ))
    local days=$(( diff_seconds / 86400 ))

    if (( days >= 365 )); then
        local years=$(( days / 365 ))
        local months=$(( (days % 365) / 30 ))
        if (( months > 0 )); then
            echo "${years}年${months}个月"
        else
            echo "${years}年"
        fi
    elif (( days >= 30 )); then
        local months=$(( days / 30 ))
        echo "${months}个月"
    else
        echo "${days}天"
    fi
}

# 判断日期是否在指定年限之前
is_older_than() {
    local branch_date="$1"
    local years="$2"
    local cutoff_year
    cutoff_year=$(( $(date +%Y) - years ))
    local cutoff="${cutoff_year}-$(date +%m-%d)"
    [[ "$branch_date" < "$cutoff" ]]
}

# 判断日期是否在指定范围内
is_in_date_range() {
    local branch_date="$1"
    local start_date="${2:-}"
    local end_date="${3:-}"
    if [[ -n "$start_date" && "$branch_date" < "$start_date" ]]; then
        return 1
    fi
    if [[ -n "$end_date" && "$branch_date" > "$end_date" ]]; then
        return 1
    fi
    return 0
}

# ============================================================
# 交互辅助
# ============================================================

# 确认操作
confirm() {
    local prompt="${1:-确认执行？}"
    local default="${2:-N}"

    if [[ "$default" == "Y" ]]; then
        printf "  %s [Y/n]: " "$prompt"
    else
        printf "  %s [y/N]: " "$prompt"
    fi
    read -r answer
    answer="${answer:-$default}"
    # 使用正则匹配代替 ${var,,}（兼容 Bash 3.2）
    [[ "$answer" =~ ^[yY]$ ]]
}

# 清屏
clear_screen() {
    clear
}

# 暂停
press_any_key() {
    printf "\n  ${DIM}按回车键继续...${RESET}"
    read -r
}
