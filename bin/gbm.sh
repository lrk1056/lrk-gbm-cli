#!/usr/bin/env bash
#
# gbm-cli - Git 分支管理工具
#
# 功能：查询分支信息（创建时间、创建人、合并状态）+ 交互式删除
# 用法：gbm-cli [命令]
#
# 命令：
#   list      查看所有远程分支
#   old       按时间筛选过期分支
#   unmerged  查看未合并分支
#   delete    删除分支
#   --help    显示帮助信息
#   --version 显示版本号
#

set -euo pipefail

# ============================================================
# 版本
# ============================================================
VERSION="1.0.1"

# ============================================================
# 加载模块（解析软链接获取真实路径）
# ============================================================
SOURCE="${BASH_SOURCE[0]}"
while [ -L "$SOURCE" ]; do
    DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
    SOURCE="$(readlink "$SOURCE")"
    [[ $SOURCE != /* ]] && SOURCE="$DIR/$SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
LIB_DIR="$SCRIPT_DIR/../lib"

source "$LIB_DIR/utils.sh"
source "$LIB_DIR/config.sh"
source "$LIB_DIR/git-ops.sh"
source "$LIB_DIR/ui.sh"
source "$LIB_DIR/commands/list.sh"
source "$LIB_DIR/commands/delete.sh"
source "$LIB_DIR/commands/unmerged.sh"
source "$LIB_DIR/commands/old.sh"

# ============================================================
# 帮助信息
# ============================================================
show_help() {
    printf '\n'
    printf '  %b%b🌿 gbm-cli - Git 分支管理工具%b v%s\n' "$BOLD" "$CYAN" "$RESET" "$VERSION"
    printf '\n'
    printf '  %b用法:%b\n' "$BOLD" "$RESET"
    printf '    gbm-cli [命令]\n'
    printf '\n'
    printf '  %b命令:%b\n' "$BOLD" "$RESET"
    printf '    %blist%b      查看所有远程分支\n' "$BOLD" "$RESET"
    printf '    %bold%b       按时间筛选过期分支\n' "$BOLD" "$RESET"
    printf '    %bunmerged%b  查看未合并分支\n' "$BOLD" "$RESET"
    printf '    %bdelete%b    删除分支（本地/远程）\n' "$BOLD" "$RESET"
    printf '    %b--help%b    显示帮助信息\n' "$BOLD" "$RESET"
    printf '    %b--version%b 显示版本号\n' "$BOLD" "$RESET"
    printf '\n'
    printf '  %b交互模式:%b\n' "$BOLD" "$RESET"
    printf '    不带参数运行 `gbm-cli` 进入交互式菜单\n'
    printf '\n'
    printf '  %b配置:%b\n' "$BOLD" "$RESET"
    printf '    %bGBM_MAIN_BRANCH%b  覆盖主分支名称（默认自动检测）\n' "$BOLD" "$RESET"
    printf '\n'
    printf '  %b示例:%b\n' "$BOLD" "$RESET"
    printf '    gbm-cli                              # 进入交互菜单\n'
    printf '    gbm-cli list                         # 查看所有远程分支\n'
    printf '    gbm-cli unmerged                     # 查看未合并分支\n'
    printf '    gbm-cli delete                       # 删除分支\n'
    printf '    GBM_MAIN_BRANCH=main gbm-cli list    # 指定主分支\n'
    printf '\n'
    printf '  %b依赖:%b\n' "$BOLD" "$RESET"
    printf '    git   - 版本控制（必需）\n'
    printf '    fzf   - 交互式选择（必需）\n'
    printf '\n'
}

# ============================================================
# 依赖检查
# ============================================================

# 向上搜索最近的 git 仓库
find_nearest_git_repo() {
    local dir="$PWD"
    while [[ "$dir" != "/" ]]; do
        if [[ -d "$dir/.git" ]]; then
            echo "$dir"
            return 0
        fi
        dir="$(dirname "$dir")"
    done
    return 1
}

check_dependencies() {
    # 检查是否在 git 仓库中
    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        local current_dir="$PWD"
        printf "\n  ${RED}❌ 当前目录不是 Git 仓库${RESET}\n"
        printf "  ${DIM}当前目录: %s${RESET}\n\n" "$current_dir"

        # 尝试查找最近的 git 仓库
        local nearest_repo
        if nearest_repo=$(find_nearest_git_repo); then
            printf "  ${GREEN}💡 发现附近的 Git 仓库:${RESET}\n"
            printf "     %s\n\n" "$nearest_repo"
            printf "  ${BOLD}建议操作:${RESET}\n"
            printf "     cd %s\n" "$nearest_repo"
            printf "     gbm %s\n\n" "${1:-}"
        else
            printf "  ${YELLOW}💡 当前目录及其父目录中未找到 Git 仓库${RESET}\n\n"
            printf "  ${BOLD}你可以:${RESET}\n"
            printf "     1. cd 到你的项目目录（包含 .git 的目录）\n"
            printf "     2. 如果是新项目，运行 ${GREEN}git init${RESET} 初始化\n\n"
        fi
        exit 1
    fi

    # 检查 fzf 是否安装
    if ! command -v fzf &>/dev/null; then
        cat <<EOF

  ${RED}❌ 错误: 需要安装 fzf${RESET}

  ${BOLD}gbm-cli${RESET} 使用 fzf 提供交互式分支选择功能。

  ${BOLD}安装方法:${RESET}
    macOS:     ${GREEN}brew install fzf${RESET}
    Ubuntu:    ${GREEN}sudo apt install fzf${RESET}
    Windows:   ${GREEN}scoop install fzf${RESET}
    通用:      ${GREEN}https://github.com/junegunn/fzf#installation${RESET}

  安装完成后重新运行 gbm 即可。

EOF
        exit 1
    fi
}

# ============================================================
# 交互式菜单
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

interactive_menu() {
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

# ============================================================
# 子命令路由
# ============================================================
main_command() {
    # 先检查依赖（除了 --help 和 --version）
    case "${1:-}" in
        --help|-h)
            show_help
            exit 0
            ;;
        --version|-v)
            echo "gbm-cli v${VERSION}"
            exit 0
            ;;
    esac

    # 其他命令需要检查依赖
    check_dependencies

    case "${1:-}" in
        list)     cmd_list_all ;;
        delete)   cmd_delete ;;
        unmerged) cmd_show_unmerged ;;
        old)      cmd_filter_old ;;
        "")       interactive_menu ;;
        *)
            printf "\n  ${RED}未知命令: %s${RESET}\n" "$1"
            show_help
            exit 1
            ;;
    esac
}

# 启动
main_command "$@"
