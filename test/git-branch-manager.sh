#!/usr/bin/env bash
#
# git-branch-manager.sh - Git 分支管理工具
#
# 功能：查询分支信息（创建时间、创建人、合并状态）+ 交互式删除
# 用法：./git-branch-manager.sh
#

set -euo pipefail

# ============================================================
# 配置
# ============================================================
MAIN_BRANCH="release"
TODAY=$(date +%Y-%m-%d)

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# ============================================================
# 工具函数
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

# ============================================================
# 核心数据函数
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

# ============================================================
# 表格输出
# ============================================================

# 打印对齐表格
# 输入: pipe 分隔的数据 (分支名|日期|作者|合并状态)
print_table() {
    local data="$1"
    local title="${2:-分支列表}"

    if [[ -z "$data" ]]; then
        printf "\n  ${YELLOW}没有找到符合条件的分支${RESET}\n"
        return
    fi

    # 计算各列最大宽度（考虑中文宽度）
    local max_name=8  # "分支名" 至少 8 宽度（含中文）
    local max_date=10
    local max_author=8
    local total=0
    local merged_count=0
    local unmerged_count=0
    local earliest=""

    while IFS='|' read -r name date author merged; do
        total=$(( total + 1 ))
        if [[ "$merged" == "yes" ]]; then
            merged_count=$(( merged_count + 1 ))
        else
            unmerged_count=$(( unmerged_count + 1 ))
        fi
        [[ -z "$earliest" ]] && earliest="$date"

        local w
        w=$(display_width "$name")
        (( w > max_name )) && max_name=$w

        w=$(display_width "$author")
        (( w > max_author )) && max_author=$w
    done <<< "$data"

    # 限制列最大宽度
    (( max_name > 45 )) && max_name=45
    (( max_author > 20 )) && max_author=20

    # 打印表头
    printf "\n"
    printf "  ${BOLD}${BLUE}%s${RESET}\n\n" "$title"

    local sep="---|-"
    local header=" # | "

    header+="$(pad_to_width '分支名' $max_name)"
    sep+="$(printf '%0.s-' $(seq 1 $max_name))"
    header+=" | "
    sep+="|"

    header+="$(pad_to_width '创建日期' 10)"
    sep+="$(printf '%0.s-' $(seq 1 10))"
    header+=" | "
    sep+="|"

    header+="$(pad_to_width '创建人' $max_author)"
    sep+="$(printf '%0.s-' $(seq 1 $max_author))"
    header+=" | "
    sep+="|"

    header+="$(pad_to_width '合并状态' 10)"
    sep+="$(printf '%0.s-' $(seq 1 10))"

    printf "  ${DIM}${header}${RESET}\n"
    printf "  ${DIM}${sep}${RESET}\n"

    # 打印数据行
    local idx=0
    while IFS='|' read -r name date author merged; do
        idx=$(( idx + 1 ))
        local merged_display
        local age_display

        if [[ "$merged" == "yes" ]]; then
            merged_display="${GREEN}✅ 已合并${RESET}"
        else
            merged_display="${RED}❌ 未合并${RESET}"
        fi

        local age
        age=$(calc_age "$date")

        # 截断过长的分支名
        local display_name="$name"
        local name_width
        name_width=$(display_width "$name")
        if (( name_width > max_name )); then
            display_name="${name:0:$((max_name - 3))}..."
        fi

        printf "  "
        printf "%3s | " "$idx"
        printf "%s | " "$(pad_to_width "$display_name" $max_name)"
        printf "%s | " "$date"
        printf "%s | " "$(pad_to_width "$author" $max_author)"
        printf "%b\n" "$merged_display"
    done <<< "$data"

    # 分隔线
    printf "  ${DIM}${sep}${RESET}\n"

    # 汇总统计
    printf "\n  ${BOLD}汇总:${RESET} 共 ${BOLD}%d${RESET} 个分支" "$total"
    printf " | ${GREEN}已合并: %d${RESET}" "$merged_count"
    printf " | ${RED}未合并: %d${RESET}" "$unmerged_count"
    printf " | 最早: %s\n" "$earliest"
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

# 时间范围选择菜单
# 设置全局变量: _filter_start_date, _filter_end_date, _filter_label
select_time_range() {
    while true; do
        clear_screen
        printf "\n  ${BOLD}${CYAN}📅 请选择时间范围过滤${RESET}\n\n"
        printf "    ${BOLD}1${RESET}) 所有分支\n"
        printf "    ${BOLD}2${RESET}) 1年以上\n"
        printf "    ${BOLD}3${RESET}) 2年以上\n"
        printf "    ${BOLD}4${RESET}) 自定义时间段\n"
        printf "    ${BOLD}0${RESET}) 返回\n"
        printf "\n  请选择 [0-4]: "
        read -r choice

        case "$choice" in
            1)
                _filter_start_date=""
                _filter_end_date=""
                _filter_label="所有分支"
                return 0
                ;;
            2)
                _filter_start_date=""
                local cy=$(( $(date +%Y) - 1 ))
                _filter_end_date="${cy}-$(date +%m-%d)"
                _filter_label="1年以上"
                return 0
                ;;
            3)
                _filter_start_date=""
                local cy=$(( $(date +%Y) - 2 ))
                _filter_end_date="${cy}-$(date +%m-%d)"
                _filter_label="2年以上"
                return 0
                ;;
            4)
                printf "\n  起始日期 (YYYY-MM-DD, 回车跳过): "
                read -r _filter_start_date
                printf "  截止日期 (YYYY-MM-DD, 回车跳过): "
                read -r _filter_end_date
                _filter_label="自定义"
                [[ -n "$_filter_start_date" ]] && _filter_label+=" (${_filter_start_date}~" || _filter_label+=" (~"
                [[ -n "$_filter_end_date" ]] && _filter_label+="${_filter_end_date})" || _filter_label+=")"
                return 0
                ;;
            0) return 1 ;;
            *) printf "\n  ${RED}无效选择${RESET}" ; sleep 1 ;;
        esac
    done
}

# ============================================================
# 交互式选择（基于 fzf）
# ============================================================

# 使用 fzf 进行交互式多选
# 输入: $1=数据(pipe分隔: 分支名|日期|作者|合并状态), $2=起始日期, $3=截止日期
# 输出: 通过全局变量 _checkbox_result 返回选中的分支名（空格分隔）
checkbox_select() {
    local data="$1"
    local start_date="${2:-}"
    local end_date="${3:-}"

    # 按时间范围过滤并格式化
    # 格式: 分支名 | 日期 | 作者 | 合并状态
    # 分支名放最前面，避免 emoji 与 fzf 选择指示条重叠
    local filtered=""
    local total=0 merged_count=0
    while IFS='|' read -r name date author merged; do
        [[ -z "$name" ]] && continue
        if is_in_date_range "$date" "$start_date" "$end_date"; then
            local status
            if [[ "$merged" == "yes" ]]; then
                status="✅ 已合并"
                (( merged_count++ )) || true
            else
                status="❌ 未合并"
            fi
            local line="${name} | ${date} | ${author} | ${status}"
            if [[ -z "$filtered" ]]; then
                filtered="$line"
            else
                filtered="${filtered}"$'\n'"${line}"
            fi
            (( total++ )) || true
        fi
    done <<< "$data"

    if (( total == 0 )); then
        printf "\n  ${YELLOW}没有符合条件的分支${RESET}\n"
        return 1
    fi

    local header="TAB多选 | 空格切换 | 回车确认 | q返回 | 共${total}个（已合并:${merged_count}）"

    # 调用 fzf
    local result
    result=$(echo "$filtered" | fzf \
        --multi \
        --header="$header" \
        --header-first \
        --height=~80% \
        --reverse \
        --border \
        --ansi \
        --delimiter='|' \
        --bind='space:toggle' \
        --prompt="选择> " \
        --preview='branch=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$1); print \$1}"); author=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$3); print \$3}"); date=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$2); print \$2}"); merge_status=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$4); print \$4}"); git rev-parse "origin/$branch" &>/dev/null && ref="origin/$branch" || ref="$branch"; printf "┌─ 分支信息 ─────────────────┐\n│ %-28s│\n│                             │\n│ 创建人: %-20s│\n│ 创建日期: %-18s│\n│ 合并状态: %-18s│\n│ ───────────────────────── │\n" "$branch" "$author" "$date" "$merge_status"; last_commit=$(git log -1 --format="%ci" "$ref" 2>/dev/null); if [[ -n "$last_commit" ]]; then printf "│ 最后提交: %-18s│\n" "$last_commit"; last_msg=$(git log -1 --format="%s" "$ref" 2>/dev/null); printf "│ 提交信息: %-20s│\n" "${last_msg:0:20}"; else printf "│ 最后提交: 无记录            │\n│ 提交信息: 无记录            │\n"; fi; commits=$(git rev-list --count "$ref" 2>/dev/null || echo "0"); printf "│ 提交数量: %-20s│\n" "${commits} 个"; counts=$(git rev-list --left-right --count "release...$ref" 2>/dev/null || echo "0 0"); ahead=$(echo "$counts" | awk "{print \$1}"); behind=$(echo "$counts" | awk "{print \$2}"); if [[ "$merge_status" == *"已合并"* ]]; then printf "│ 与主分支: 已合并 (%s↑ %s↓)  │\n" "$ahead" "$behind"; else printf "│ 与主分支: 未合并 (%s↑ %s↓)  │\n" "$ahead" "$behind"; fi; printf "└─────────────────────────────\n"' \
        --preview-window=right:35% \
        2>/dev/null) || return 1

    # 解析 fzf 输出，提取分支名（第一列）
    local branch_names=""
    while IFS='|' read -r name _rest; do
        name=$(echo "$name" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        if [[ -n "$name" ]]; then
            if [[ -z "$branch_names" ]]; then
                branch_names="$name"
            else
                branch_names="$branch_names $name"
            fi
        fi
    done <<< "$result"

    if [[ -z "$branch_names" ]]; then
        printf "\n  ${YELLOW}未选择任何分支${RESET}\n"
        return 1
    fi

    _checkbox_result="$branch_names"
    return 0
}

# ============================================================
# 菜单命令实现
# ============================================================

# 功能1: 查看所有远程分支
cmd_list_all() {
    clear_screen
    printf "\n  ${BOLD}${CYAN}📋 查看所有远程分支${RESET}\n"
    printf "  ${DIM}正在获取数据...${RESET}"

    local data
    data=$(get_remote_branch_info)

    print_table "$data" "所有远程分支（共 $(echo "$data" | wc -l | tr -d ' ') 个）"
    press_any_key
}

# 功能2: 按时间筛选过期分支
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

# 功能3: 查看未合并分支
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

# 功能4: 删除分支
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

# ============================================================
# 菜单与主循环
# ============================================================

menu() {
    clear_screen
    printf "\n"
    printf "  ${BOLD}${CYAN}╔══════════════════════════════════╗${RESET}\n"
    printf "  ${BOLD}${CYAN}║       🌿 Git 分支管理工具        ║${RESET}\n"
    printf "  ${BOLD}${CYAN}╠══════════════════════════════════╣${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}                              ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}  ${BOLD}1${RESET}. 查看所有远程分支          ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}  ${BOLD}2${RESET}. 按时间筛选过期分支        ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}  ${BOLD}3${RESET}. 查看未合并分支            ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}  ${BOLD}4${RESET}. 删除分支                 ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}  ${BOLD}5${RESET}. 退出                     ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}║${RESET}                              ${BOLD}${CYAN}║${RESET}\n"
    printf "  ${BOLD}${CYAN}╚══════════════════════════════════╝${RESET}\n"
    printf "\n  主分支: ${GREEN}${MAIN_BRANCH}${RESET}  |  当前日期: ${TODAY}\n"
    printf "\n  请选择 [1-5]: "
}

main() {
    # 检查 fzf 是否安装
    if ! command -v fzf &>/dev/null; then
        printf "\n  ${RED}❌ 错误: 需要安装 fzf${RESET}\n\n"
        printf "  安装方法:\n"
        printf "    macOS:   ${GREEN}brew install fzf${RESET}\n"
        printf "    Ubuntu:  ${GREEN}sudo apt install fzf${RESET}\n"
        printf "    其他:    ${GREEN}https://github.com/junegunn/fzf#installation${RESET}\n\n"
        exit 1
    fi

    # 检查是否在 git 仓库中
    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        printf "  ${RED}❌ 错误: 当前目录不是 Git 仓库${RESET}\n"
        exit 1
    fi

    while true; do
        menu
        read -r choice

        case "$choice" in
            1) cmd_list_all ;;
            2) cmd_filter_old ;;
            3) cmd_show_unmerged ;;
            4) cmd_delete ;;
            5)
                printf "\n  ${GREEN}再见！${RESET}\n\n"
                exit 0
                ;;
            *)
                printf "\n  ${RED}无效选择，请重新输入${RESET}\n"
                sleep 1
                ;;
        esac
    done
}

# 启动
main "$@"
