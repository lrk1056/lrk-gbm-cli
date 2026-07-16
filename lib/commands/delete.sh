#!/usr/bin/env bash
#
# lib/commands/delete.sh - delete 命令
#
# 删除分支（本地/远程）
#

set -euo pipefail

cmd_delete() {
    clear_screen
    printf "\n  ${BOLD}${CYAN}🗑️  删除分支${RESET}\n\n"
    printf "  请选择删除类型:\n\n"
    printf "    ${BOLD}1${RESET}) 删除本地分支\n"
    printf "    ${BOLD}2${RESET}) 删除远程分支\n"
    printf "    ${BOLD}0${RESET}) 返回主菜单\n"
    printf "\n  请选择 [0-2]: "
    read -r choice

    case "$choice" in
        1) cmd_delete_local ;;
        2) cmd_delete_remote ;;
        0) return ;;
        *) printf "\n  ${RED}无效选择${RESET}\n"; press_any_key ;;
    esac
}

# 删除本地分支（fzf 交互选择）
cmd_delete_local() {
    # 获取数据
    clear_screen
    printf "\n  ${DIM}正在获取数据...${RESET}"
    local data
    data=$(get_local_branch_info)

    if [[ -z "$data" ]]; then
        printf "\n\n  ${YELLOW}没有本地分支${RESET}\n"
        press_any_key
        return
    fi

    # 排除当前分支
    local current_branch
    current_branch=$(git branch --show-current 2>/dev/null)

    local filtered=""
    while IFS='|' read -r name date author merged; do
        if [[ "$name" != "$current_branch" ]]; then
            if [[ -z "$filtered" ]]; then
                filtered="${name}|${date}|${author}|${merged}"
            else
                filtered="${filtered}"$'\n'"${name}|${date}|${author}|${merged}"
            fi
        fi
    done <<< "$data"

    if [[ -z "$filtered" ]]; then
        printf "\n\n  ${YELLOW}没有可删除的本地分支（排除了当前分支: ${current_branch}）${RESET}\n"
        press_any_key
        return
    fi

    # 选择时间范围
    if ! select_time_range; then
        return
    fi

    # 复选框选择
    _checkbox_result=""
    checkbox_select "$filtered" "${_filter_start_date:-}" "${_filter_end_date:-}" || return
    local selection="$_checkbox_result"

    # selection 现在是分支名列表（空格分隔）
    # 从原始数据中查找每个选中分支的合并状态
    clear_screen
    local -a selected_names=()
    local -a selected_merged=()
    local unmerged_warn=0

    for name in $selection; do
        selected_names+=("$name")
        # 从 filtered 数据中查找合并状态
        local merged="no"
        while IFS='|' read -r bname _date _author bmerged; do
            if [[ "$bname" == "$name" ]]; then
                merged="$bmerged"
                break
            fi
        done <<< "$filtered"
        selected_merged+=("$merged")
        if [[ "$merged" == "no" ]]; then
            unmerged_warn=1
        fi
    done

    printf "\n  ${BOLD}${CYAN}即将删除以下 ${#selected_names[@]} 个本地分支:${RESET}\n\n"
    local i
    for (( i=0; i<${#selected_names[@]}; i++ )); do
        local prefix="    "
        if [[ "${selected_merged[$i]}" == "yes" ]]; then
            printf "${prefix}%s\n" "${selected_names[$i]}"
        else
            printf "${prefix}${YELLOW}%s (⚠️ 未合并)${RESET}\n" "${selected_names[$i]}"
        fi
    done

    if (( unmerged_warn )); then
        printf "\n  ${YELLOW}⚠️  存在未合并分支，删除后代码将丢失！${RESET}\n"
    fi

    printf "\n"
    if ! confirm "确认删除？"; then
        printf "  ${DIM}已取消${RESET}\n"
        press_any_key
        return
    fi

    # 执行删除
    printf "\n"
    local success=0 fail=0
    for (( i=0; i<${#selected_names[@]}; i++ )); do
        local name="${selected_names[$i]}"
        if [[ "${selected_merged[$i]}" == "no" ]]; then
            if git branch -D "$name" 2>/dev/null; then
                printf "  ${GREEN}✅ 已删除: %s${RESET}\n" "$name"
                success=$(( success + 1 ))
            else
                printf "  ${RED}❌ 删除失败: %s${RESET}\n" "$name"
                fail=$(( fail + 1 ))
            fi
        else
            if git branch -d "$name" 2>/dev/null; then
                printf "  ${GREEN}✅ 已删除: %s${RESET}\n" "$name"
                success=$(( success + 1 ))
            else
                printf "  ${RED}❌ 删除失败: %s${RESET}\n" "$name"
                fail=$(( fail + 1 ))
            fi
        fi
    done

    printf "\n  ${BOLD}结果:${RESET} 成功 ${GREEN}%d${RESET} 个" "$success"
    (( fail > 0 )) && printf ", 失败 ${RED}%d${RESET} 个" "$fail"
    printf "\n"
    press_any_key
}

# 删除远程分支（fzf 交互选择）
cmd_delete_remote() {
    clear_screen
    printf "\n  ${DIM}正在获取数据...${RESET}"
    local data
    data=$(get_remote_branch_info)

    # 排除主分支和 HEAD
    local filtered=""
    while IFS='|' read -r name date author merged; do
        if [[ "$name" != "$MAIN_BRANCH" && "$name" != "HEAD" && "$name" != "master" ]]; then
            if [[ -z "$filtered" ]]; then
                filtered="${name}|${date}|${author}|${merged}"
            else
                filtered="${filtered}"$'\n'"${name}|${date}|${author}|${merged}"
            fi
        fi
    done <<< "$data"

    if [[ -z "$filtered" ]]; then
        printf "\n\n  ${YELLOW}没有可删除的远程分支${RESET}\n"
        press_any_key
        return
    fi

    # 选择时间范围
    if ! select_time_range; then
        return
    fi

    # 复选框选择
    _checkbox_result=""
    checkbox_select "$filtered" "${_filter_start_date:-}" "${_filter_end_date:-}" || return
    local selection="$_checkbox_result"

    # selection 现在是分支名列表（空格分隔）
    # 从原始数据中查找每个选中分支的合并状态
    clear_screen
    local -a selected_names=()
    local -a selected_merged=()
    local unmerged_warn=0

    for name in $selection; do
        selected_names+=("$name")
        local merged="no"
        while IFS='|' read -r bname _date _author bmerged; do
            if [[ "$bname" == "$name" ]]; then
                merged="$bmerged"
                break
            fi
        done <<< "$filtered"
        selected_merged+=("$merged")
        if [[ "$merged" == "no" ]]; then
            unmerged_warn=1
        fi
    done

    printf "\n  ${BOLD}${CYAN}即将删除以下 ${#selected_names[@]} 个远程分支:${RESET}\n\n"
    local i
    for (( i=0; i<${#selected_names[@]}; i++ )); do
        if [[ "${selected_merged[$i]}" == "yes" ]]; then
            printf "    origin/%s\n" "${selected_names[$i]}"
        else
            printf "    ${YELLOW}origin/%s (⚠️ 未合并)${RESET}\n" "${selected_names[$i]}"
        fi
    done

    if (( unmerged_warn )); then
        printf "\n  ${YELLOW}⚠️  存在未合并分支，删除后远程代码将丢失！${RESET}\n"
    fi

    printf "\n  ${DIM}将执行: git push origin --delete <branch>${RESET}\n\n"
    if ! confirm "确认删除？"; then
        printf "  ${DIM}已取消${RESET}\n"
        press_any_key
        return
    fi

    # 执行删除
    printf "\n"
    local success=0 fail=0
    for (( i=0; i<${#selected_names[@]}; i++ )); do
        local name="${selected_names[$i]}"
        if git push origin --delete "$name" 2>/dev/null; then
            printf "  ${GREEN}✅ 已删除: origin/%s${RESET}\n" "$name"
            success=$(( success + 1 ))
        else
            printf "  ${RED}❌ 删除失败: origin/%s${RESET}\n" "$name"
            fail=$(( fail + 1 ))
        fi
    done

    printf "\n  ${BOLD}结果:${RESET} 成功 ${GREEN}%d${RESET} 个" "$success"
    (( fail > 0 )) && printf ", 失败 ${RED}%d${RESET} 个" "$fail"
    printf "\n"
    press_any_key
}
