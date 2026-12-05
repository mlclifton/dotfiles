#!/usr/bin/env bash

# Dotfiles Manager - Machine-to-Repo Diff Utility
# Purpose: Report differences between this Omarchy machine and the dotfiles repository
#          (tracked configs, Omarchy shell plugins, and untracked local customizations).

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=lib/common.sh
source "$DOTFILES_DIR/scripts/lib/common.sh"

# --- Options ---
VERBOSE=false
CHECK_PLUGINS=true
CHECK_UNTRACKED=true
EXPLICIT_PROFILE=""
PROFILE_NAME=""
TARGET_PATH=""

# Allow overriding system paths in tests
OMARCHY_STOCK_CONFIG_DIR="${OMARCHY_STOCK_CONFIG_DIR:-/usr/share/omarchy/config}"
SYSTEM_APPS_DIR="${SYSTEM_APPS_DIR:-/usr/share/applications}"

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS] [PATH]

Compare this Omarchy machine against the dotfiles repository.

Options:
  -p, --profile <name>   Compare against base + profiles/<name> overlay.
                         Use 'none' to force base-only comparison.
                         Falls back to \$DOTFILES_PROFILE or ~/.config/dotfiles-profile.
  -v, --verbose          Show full unified diffs for drifted files and list matching items.
  --no-plugins           Skip Omarchy shell plugins comparison.
  --no-untracked         Skip scanning for untracked local Omarchy customizations.
  -h, --help             Display this help message.

Arguments:
  [PATH]                 Optional. Restrict config comparison to a specific directory.

Exit status:
  0  No config drift, missing files, wrong symlinks, or plugin differences.
  1  One or more differences detected.

Examples:
  $(basename "$0")
  $(basename "$0") --verbose
  $(basename "$0") --profile laptop
  $(basename "$0") ~/.config/hypr
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -p|--profile)
            if [[ $# -lt 2 || "$2" == -* ]]; then
                log_error "Option $1 requires a profile name."
                exit 1
            fi
            EXPLICIT_PROFILE="$2"
            shift 2
            ;;
        --profile=*)
            EXPLICIT_PROFILE="${1#--profile=}"
            shift
            ;;
        -v|--verbose)   VERBOSE=true; shift ;;
        --no-plugins)   CHECK_PLUGINS=false; shift ;;
        --no-untracked) CHECK_UNTRACKED=false; shift ;;
        -h|--help)      show_help; exit 0 ;;
        -*)             log_error "Unknown option: $1"; show_help; exit 1 ;;
        *)
            if [[ -z "$TARGET_PATH" ]]; then
                TARGET_PATH="$1"
                shift
            else
                log_error "Multiple paths specified: $TARGET_PATH and $1"
                show_help
                exit 1
            fi
            ;;
    esac
done

if [[ -n "$TARGET_PATH" ]]; then
    if [[ ! -d "$TARGET_PATH" ]]; then
        log_error "Target path does not exist or is not a directory: $TARGET_PATH"
        exit 1
    fi
    TARGET_PATH="$(cd "$TARGET_PATH" && pwd)"
fi

# --- Counters ---
COUNT_LINKED=0
COUNT_IDENTICAL=0
COUNT_DRIFT=0
COUNT_WRONG_LINK=0
COUNT_MISSING=0

COUNT_PLUGIN_OK=0
COUNT_PLUGIN_STATE=0
COUNT_PLUGIN_MISSING=0
COUNT_PLUGIN_EXTRA=0

COUNT_UNTRACKED=0

print_section() {
    echo ""
    echo -e "${BOLD}=== $1 ===${NC}"
}

diff_configs() {
    declare -A file_map=()
    declare -A source_map=()
    collect_layered_configs "$DOTFILES_DIR" "$PROFILE_NAME" file_map source_map

    # Export tracked paths for the untracked-config check
    TRACKED_REL_PATHS=()

    print_section "Tracked Config Files"

    if [[ ${#file_map[@]} -eq 0 ]]; then
        log_warn "No tracked config files found in repository."
        return 0
    fi

    local sorted_rel_paths=()
    mapfile -t sorted_rel_paths < <(printf '%s\n' "${!file_map[@]}" | sort)

    local rel_path repo_file src_label local_file tag
    for rel_path in "${sorted_rel_paths[@]}"; do
        TRACKED_REL_PATHS+=("$rel_path")

        local full_target="$HOME/$rel_path"
        if [[ -n "$TARGET_PATH" ]] && [[ "$full_target" != "$TARGET_PATH" && "$full_target" != "$TARGET_PATH/"* ]]; then
            continue
        fi

        repo_file="${file_map[$rel_path]}"
        src_label="${source_map[$rel_path]}"
        local_file="$HOME/$rel_path"

        tag=""
        if [[ "$src_label" != "base" ]]; then
            tag=" ${CYAN}[$src_label]${NC}"
        fi

        if [[ -L "$local_file" ]]; then
            local link_target
            link_target="$(readlink "$local_file")"
            if [[ "$link_target" == "$repo_file" ]]; then
                COUNT_LINKED=$((COUNT_LINKED + 1))
                if [[ "$VERBOSE" == "true" ]]; then
                    echo -e "  ${GREEN}[LINKED]${NC}    ~/$rel_path$tag"
                fi
            else
                COUNT_WRONG_LINK=$((COUNT_WRONG_LINK + 1))
                local content_note="content differs"
                if [[ -e "$local_file" ]] && cmp -s "$local_file" "$repo_file"; then
                    content_note="content identical"
                fi
                echo -e "  ${YELLOW}[SYMLINK]${NC}   ~/$rel_path$tag -> $link_target ($content_note)"
            fi
        elif [[ -e "$local_file" ]]; then
            if cmp -s "$local_file" "$repo_file"; then
                COUNT_IDENTICAL=$((COUNT_IDENTICAL + 1))
                if [[ "$VERBOSE" == "true" ]]; then
                    echo -e "  ${CYAN}[IDENTICAL]${NC} ~/$rel_path$tag ${DIM}(copy, not symlinked)${NC}"
                fi
            else
                COUNT_DRIFT=$((COUNT_DRIFT + 1))
                local diff_stats
                diff_stats="$( (diff -u "$repo_file" "$local_file" 2>/dev/null || true) | awk '
                    /^\+[^+]/ { added++ }
                    /^-[^-]/  { removed++ }
                    END { printf "+%d/-%d lines", added+0, removed+0 }
                ')"
                echo -e "  ${RED}[DRIFT]${NC}     ~/$rel_path$tag (${diff_stats})"
                if [[ "$VERBOSE" == "true" ]]; then
                    (diff -u --color=always --label "repo:$rel_path" --label "local:~/$rel_path" "$repo_file" "$local_file" || true) | sed 's/^/    /'
                fi
            fi
        else
            COUNT_MISSING=$((COUNT_MISSING + 1))
            echo -e "  ${RED}[MISSING]${NC}   ~/$rel_path$tag ${DIM}(in repo, absent locally)${NC}"
        fi
    done

    if [[ "$VERBOSE" == "false" ]] && (( COUNT_DRIFT == 0 && COUNT_WRONG_LINK == 0 && COUNT_MISSING == 0 )); then
        if (( COUNT_IDENTICAL > 0 && COUNT_LINKED == 0 )); then
            echo -e "  ${GREEN}All $COUNT_IDENTICAL tracked files match repo content${NC} ${DIM}(local copies, not yet symlinked; run --verbose to list)${NC}"
        elif (( COUNT_IDENTICAL > 0 )); then
            echo -e "  ${GREEN}All $((COUNT_LINKED + COUNT_IDENTICAL)) tracked files match repo content${NC} ${DIM}($COUNT_LINKED symlinked, $COUNT_IDENTICAL identical copies)${NC}"
        else
            echo -e "  ${GREEN}All $COUNT_LINKED tracked files are symlinked and in sync.${NC}"
        fi
    fi
}

diff_plugins() {
    print_section "Omarchy Shell Plugins"

    declare -A plugin_state=()
    declare -A plugin_source=()
    declare -A plugin_origin=()
    load_layered_plugins "$DOTFILES_DIR" "$PROFILE_NAME" plugin_state plugin_source plugin_origin

    # Gather live states from `omarchy plugin list` if available
    declare -A local_state=()
    local has_omarchy_cli=false
    if command -v omarchy &>/dev/null; then
        local line id st src _rest
        while IFS= read -r line; do
            read -r id st src _rest <<< "$line"
            [[ "$id" == "ID" || -z "$id" ]] && continue
            if [[ "$st" == "enabled" || "$st" == "disabled" ]]; then
                local_state["$id"]="$st"
                has_omarchy_cli=true
            fi
        done < <(omarchy plugin list 2>/dev/null || true)
    fi

    local plugins_dir="$HOME/.config/omarchy/plugins"

    if [[ ${#plugin_state[@]} -gt 0 ]]; then
        local sorted_ids=()
        mapfile -t sorted_ids < <(printf '%s\n' "${!plugin_state[@]}" | sort)

        local id desired_state origin tag
        for id in "${sorted_ids[@]}"; do
            desired_state="${plugin_state[$id]}"
            origin="${plugin_origin[$id]}"
            tag=""
            if [[ "$origin" != "base" ]]; then
                tag=" ${CYAN}[$origin]${NC}"
            fi

            if [[ ! -d "$plugins_dir/$id" ]]; then
                COUNT_PLUGIN_MISSING=$((COUNT_PLUGIN_MISSING + 1))
                echo -e "  ${RED}[MISSING]${NC}   $id$tag ${DIM}(repo: $desired_state, ${plugin_source[$id]})${NC}"
                continue
            fi

            if [[ "$has_omarchy_cli" == "true" && -n "${local_state[$id]:-}" ]]; then
                if [[ "${local_state[$id]}" == "$desired_state" ]]; then
                    COUNT_PLUGIN_OK=$((COUNT_PLUGIN_OK + 1))
                    if [[ "$VERBOSE" == "true" ]]; then
                        echo -e "  ${GREEN}[OK]${NC}        $id$tag ($desired_state)"
                    fi
                else
                    COUNT_PLUGIN_STATE=$((COUNT_PLUGIN_STATE + 1))
                    echo -e "  ${YELLOW}[STATE]${NC}     $id$tag (local: ${local_state[$id]}, repo: $desired_state)"
                fi
            else
                COUNT_PLUGIN_OK=$((COUNT_PLUGIN_OK + 1))
                if [[ "$VERBOSE" == "true" ]]; then
                    echo -e "  ${GREEN}[OK]${NC}        $id$tag (installed)"
                fi
            fi
        done
    fi

    # Find third-party plugins installed locally that are not in the manifest
    if [[ -d "$plugins_dir" ]]; then
        local entry id remote_url
        while IFS= read -r -d '' entry; do
            id="$(basename "$entry")"
            if [[ -z "${plugin_state[$id]:-}" ]]; then
                COUNT_PLUGIN_EXTRA=$((COUNT_PLUGIN_EXTRA + 1))
                remote_url="local"
                if [[ -d "$entry/.git" ]]; then
                    remote_url="$(git -C "$entry" remote get-url origin 2>/dev/null || echo "git")"
                fi
                local st_info=""
                if [[ -n "${local_state[$id]:-}" ]]; then
                    st_info="${local_state[$id]}, "
                fi
                echo -e "  ${YELLOW}[EXTRA]${NC}     $id ${DIM}(installed locally, not in manifest: ${st_info}${remote_url})${NC}"
            fi
        done < <(find "$plugins_dir" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)
    fi

    if [[ "$VERBOSE" == "false" ]] && (( COUNT_PLUGIN_MISSING == 0 && COUNT_PLUGIN_STATE == 0 && COUNT_PLUGIN_EXTRA == 0 )); then
        echo -e "  ${GREEN}All $COUNT_PLUGIN_OK manifest plugins match this machine.${NC}"
    fi
}

is_tracked_rel_path() {
    local candidate="$1"
    local p
    for p in "${TRACKED_REL_PATHS[@]}"; do
        if [[ "$p" == "$candidate" ]]; then
            return 0
        fi
    done
    return 1
}

is_ignored_untracked() {
    local rel="$1"
    case "$rel" in
        *.sample|*.bak|*.bak.*|*.lock) return 0 ;;
        .config/chromium/Default/Preferences) return 0 ;;
        .config/btop/btop.conf) return 0 ;;
        .config/fcitx5/config) return 0 ;;
        .config/hypr/monitors.lua) return 0 ;;
        .config/hypr/input.lua) return 0 ;;
        .config/omarchy/extensions/omarchy-menu.jsonc) return 0 ;;
        .config/alacritty/alacritty.toml) return 0 ;;
        .config/kitty/kitty.conf) return 0 ;;
    esac
    return 1
}

diff_untracked_omarchy() {
    print_section "Untracked Local Omarchy Customizations"

    local found_any=false

    # 1. Compare ~/.config against stock /usr/share/omarchy/config
    if [[ -d "$OMARCHY_STOCK_CONFIG_DIR" ]]; then
        local stock_file rel_cfg rel_home local_file
        while IFS= read -r -d '' stock_file; do
            rel_cfg="${stock_file#"$OMARCHY_STOCK_CONFIG_DIR/"}"
            rel_home=".config/$rel_cfg"
            local_file="$HOME/$rel_home"

            [[ -f "$local_file" ]] || continue
            is_tracked_rel_path "$rel_home" && continue
            is_ignored_untracked "$rel_home" && continue

            if ! cmp -s "$stock_file" "$local_file"; then
                found_any=true
                COUNT_UNTRACKED=$((COUNT_UNTRACKED + 1))
                echo -e "  ${CYAN}[UNTRACKED]${NC} ~/$rel_home ${DIM}(differs from stock Omarchy default)${NC}"
            fi
        done < <(find "$OMARCHY_STOCK_CONFIG_DIR" -type f -print0 | sort -z)
    fi

    # 2. Check user .desktop overrides shadowing system /usr/share/applications entries
    local user_apps="$HOME/.local/share/applications"
    if [[ -d "$user_apps" && -d "$SYSTEM_APPS_DIR" ]]; then
        local app_file base rel_home
        while IFS= read -r -d '' app_file; do
            base="$(basename "$app_file")"
            rel_home=".local/share/applications/$base"
            [[ -f "$SYSTEM_APPS_DIR/$base" ]] || continue
            is_tracked_rel_path "$rel_home" && continue
            # Skip Omarchy's built-in foot/alacritty overrides if identical to /usr/share/omarchy
            if [[ -f "/usr/share/omarchy/applications/$base" ]] && cmp -s "$app_file" "/usr/share/omarchy/applications/$base"; then
                continue
            fi
            if ! cmp -s "$SYSTEM_APPS_DIR/$base" "$app_file"; then
                found_any=true
                COUNT_UNTRACKED=$((COUNT_UNTRACKED + 1))
                echo -e "  ${CYAN}[UNTRACKED]${NC} ~/$rel_home ${DIM}(shadows $SYSTEM_APPS_DIR/$base)${NC}"
            fi
        done < <(find "$user_apps" -maxdepth 1 -type f -name '*.desktop' -print0 | sort -z)
    fi

    if [[ "$found_any" == "false" ]]; then
        echo -e "  ${GREEN}No untracked Omarchy overrides detected.${NC}"
    fi
}

main() {
    resolve_profile "$EXPLICIT_PROFILE"
    require_profile_exists "$DOTFILES_DIR" "$PROFILE_NAME"

    echo -e "${BOLD}Dotfiles Diff Report${NC}"
    echo -e "  Repo:    $DOTFILES_DIR"
    echo -e "  Machine: $(hostname 2>/dev/null || echo unknown) ($HOME)"
    if [[ -n "$PROFILE_NAME" ]]; then
        echo -e "  Profile: ${CYAN}$PROFILE_NAME${NC} (layered over base)"
    else
        echo -e "  Profile: ${DIM}base only${NC}"
    fi

    diff_configs

    if [[ "$CHECK_PLUGINS" == "true" ]]; then
        diff_plugins
    fi

    if [[ "$CHECK_UNTRACKED" == "true" ]]; then
        diff_untracked_omarchy
    fi

    print_section "Summary"
    echo -e "  Configs: ${GREEN}$COUNT_LINKED linked${NC}, ${CYAN}$COUNT_IDENTICAL identical copies${NC}, ${RED}$COUNT_DRIFT drifted${NC}, ${YELLOW}$COUNT_WRONG_LINK other symlinks${NC}, ${RED}$COUNT_MISSING missing${NC}"
    if [[ "$CHECK_PLUGINS" == "true" ]]; then
        echo -e "  Plugins: ${GREEN}$COUNT_PLUGIN_OK matched${NC}, ${YELLOW}$COUNT_PLUGIN_STATE state differs${NC}, ${RED}$COUNT_PLUGIN_MISSING missing${NC}, ${YELLOW}$COUNT_PLUGIN_EXTRA extra locally${NC}"
    fi
    if [[ "$CHECK_UNTRACKED" == "true" ]]; then
        echo -e "  Untracked local Omarchy overrides: ${CYAN}$COUNT_UNTRACKED${NC}"
    fi

    if (( COUNT_DRIFT > 0 || COUNT_WRONG_LINK > 0 || COUNT_MISSING > 0 || COUNT_PLUGIN_STATE > 0 || COUNT_PLUGIN_MISSING > 0 || COUNT_PLUGIN_EXTRA > 0 )); then
        exit 1
    fi
    exit 0
}

main
