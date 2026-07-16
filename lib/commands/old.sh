#!/usr/bin/env bash
#
# lib/commands/old.sh - old 命令
#
# 按时间筛选过期分支
#

set -euo pipefail

cmd_filter_old() {
    clear_screen
    printf "\n  ${BOLD}${CYAN}🔍 按时间筛选过期分支${RESET}\n\n"
    printf "  请输入年限（分支创建时间超过多少年视为过期）\n"
    printf "  ${DIM}直接回车默认 1 年${RESET}\n"
    printf "\n  年限: "
    read -r years

    years="${years:-1}"

    # 验证输入
    if ! [[ "$years" =~ ^[0-9]+$ ]] || (( years <= 0 )); then
        printf "\n  ${RED}❌ 输入无效，请输入正整数${RESET}\n"
        press_any_key
        return
    fi

    clear_screen
    printf "\n  ${BOLD}${CYAN}🔍 筛选创建超过 ${years} 年的分支${RESET}\n"
    printf "  ${DIM}正在获取数据...${RESET}"

    local all_data
    all_data=$(get_remote_branch_info)

    local filtered=""
    while IFS='|' read -r name date author merged; do
        if is_older_than "$date" "$years"; then
            if [[ -z "$filtered" ]]; then
                filtered="${name}|${date}|${author}|${merged}"
            else
                filtered="${filtered}"$'\n'"${name}|${date}|${author}|${merged}"
            fi
        fi
    done <<< "$all_data"

    local count=0
    [[ -n "$filtered" ]] && count=$(echo "$filtered" | wc -l | tr -d ' ')

    print_table "$filtered" "创建超过 ${years} 年的分支（共 ${count} 个，截止日期: $(date -d "$TODAY" -v"-${years}y" +%Y-%m-%d 2>/dev/null || date -d "$TODAY -${years} years" +%Y-%m-%d 2>/dev/null || echo "${years}年前"))"
    press_any_key
}
