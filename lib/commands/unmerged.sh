#!/usr/bin/env bash
#
# lib/commands/unmerged.sh - unmerged 命令
#
# 查看未合并分支
#

set -euo pipefail

cmd_show_unmerged() {
    clear_screen
    printf "\n  ${BOLD}${CYAN}🔍 查看未合并分支${RESET}\n"
    printf "  ${DIM}正在获取数据...${RESET}"

    local all_data
    all_data=$(get_remote_branch_info)

    local filtered=""
    while IFS='|' read -r name date author merged; do
        if [[ "$merged" == "no" ]]; then
            if [[ -z "$filtered" ]]; then
                filtered="${name}|${date}|${author}|${merged}"
            else
                filtered="${filtered}"$'\n'"${name}|${date}|${author}|${merged}"
            fi
        fi
    done <<< "$all_data"

    local count=0
    [[ -n "$filtered" ]] && count=$(echo "$filtered" | wc -l | tr -d ' ')

    print_table "$filtered" "未合并到 ${MAIN_BRANCH} 的分支（共 ${count} 个）"

    # 按创建人分组统计
    if [[ -n "$filtered" ]]; then
        printf "\n  ${BOLD}按创建人分组统计:${RESET}\n"
        echo "$filtered" | awk -F'|' '{print $3}' | sort | uniq -c | sort -rn | while read -r cnt author; do
            printf "    %-20s %s 个\n" "$author" "$cnt"
        done
    fi

    press_any_key
}
