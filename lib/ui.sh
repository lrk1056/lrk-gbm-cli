#!/usr/bin/env bash
#
# lib/ui.sh - UI 组件
#
# 提供 UI 相关的组件：表格输出、fzf 交互选择、时间范围选择
#

set -euo pipefail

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

# ============================================================
# 时间范围选择
# ============================================================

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
# fzf 交互式多选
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

    # 导出主分支变量供 fzf 预览子进程使用
    export MAIN_BRANCH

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
        --preview='branch=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$1); print \$1}"); author=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$3); print \$3}"); date=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$2); print \$2}"); merge_status=$(echo {} | awk -F"|" "{gsub(/^[ \t]+|[ \t]+\$/, \"\", \$4); print \$4}"); git rev-parse "origin/$branch" &>/dev/null && ref="origin/$branch" || ref="$branch"; printf "┌─ 分支信息 ─────────────────┐\n│ %-28s│\n│                             │\n│ 创建人: %-20s│\n│ 创建日期: %-18s│\n│ 合并状态: %-18s│\n│ ───────────────────────── │\n" "$branch" "$author" "$date" "$merge_status"; last_commit=$(git log -1 --format="%ci" "$ref" 2>/dev/null); if [[ -n "$last_commit" ]]; then printf "│ 最后提交: %-18s│\n" "$last_commit"; last_msg=$(git log -1 --format="%s" "$ref" 2>/dev/null); printf "│ 提交信息: %-20s│\n" "${last_msg:0:20}"; else printf "│ 最后提交: 无记录            │\n│ 提交信息: 无记录            │\n"; fi; commits=$(git rev-list --count "$ref" 2>/dev/null || echo "0"); printf "│ 提交数量: %-20s│\n" "${commits} 个"; counts=$(git rev-list --left-right --count "${MAIN_BRANCH}...$ref" 2>/dev/null || echo "0 0"); ahead=$(echo "$counts" | awk "{print \$1}"); behind=$(echo "$counts" | awk "{print \$2}"); if [[ "$merge_status" == *"已合并"* ]]; then printf "│ 与主分支: 已合并 (%s↑ %s↓)  │\n" "$ahead" "$behind"; else printf "│ 与主分支: 未合并 (%s↑ %s↓)  │\n" "$ahead" "$behind"; fi; printf "└─────────────────────────────\n"' \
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
