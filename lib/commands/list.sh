#!/usr/bin/env bash
#
# lib/commands/list.sh - list 命令
#
# 查看所有远程分支
#

set -euo pipefail

cmd_list_all() {
    clear_screen
    printf "\n  ${BOLD}${CYAN}📋 查看所有远程分支${RESET}\n"
    printf "  ${DIM}正在获取数据...${RESET}"

    local data
    data=$(get_remote_branch_info)

    print_table "$data" "所有远程分支（共 $(echo "$data" | wc -l | tr -d ' ') 个）"
    press_any_key
}
