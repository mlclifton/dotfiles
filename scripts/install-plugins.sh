#!/usr/bin/env bash

# Dotfiles Manager - Omarchy Shell Plugins Installer
# Purpose: Install and reconcile Omarchy shell plugins from plugins/omarchy-plugins.txt
#          plus optional profile overlay profiles/<profile>/plugins/omarchy-plugins.txt.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=lib/common.sh
source "$DOTFILES_DIR/scripts/lib/common.sh"

DRY_RUN=false
NON_INTERACTIVE=false
EXPLICIT_PROFILE=""
PROFILE_NAME=""

run_cmd() {
    local cmd=("$@")
    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}[DRY-RUN]${NC} ${cmd[*]}"
        return 0
    fi
    "${cmd[@]}"
}

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Install and reconcile Omarchy shell plugins from the dotfiles manifest.

Options:
  -p, --profile <name>   Layer profiles/<name>/plugins/omarchy-plugins.txt over base manifest.
                         Use 'none' to force base-only mode.
  --dry-run              Show what would be installed/toggled without making changes.
  -y, --yes              Non-interactive mode (passed through to omarchy plugin commands).
  -h, --help             Display this help message.

Examples:
  $(basename "$0") --dry-run
  $(basename "$0") --profile laptop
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
        --dry-run)  DRY_RUN=true; shift ;;
        -y|--yes)   NON_INTERACTIVE=true; shift ;;
        -h|--help)  show_help; exit 0 ;;
        *)          log_error "Unknown option: $1"; show_help; exit 1 ;;
    esac
done

main() {
    resolve_profile "$EXPLICIT_PROFILE"
    require_profile_exists "$DOTFILES_DIR" "$PROFILE_NAME"

    if ! command -v omarchy &>/dev/null; then
        if [[ "$DRY_RUN" == "true" ]]; then
            log_warn "'omarchy' CLI not found on PATH (continuing in dry-run mode)."
        else
            log_error "'omarchy' CLI not found on PATH. Run this on an Omarchy machine."
            exit 1
        fi
    fi

    declare -A plugin_state=()
    declare -A plugin_source=()
    declare -A plugin_origin=()
    load_layered_plugins "$DOTFILES_DIR" "$PROFILE_NAME" plugin_state plugin_source plugin_origin

    if [[ ${#plugin_state[@]} -eq 0 ]]; then
        log_warn "No plugins found in manifest."
        exit 0
    fi

    if [[ -n "$PROFILE_NAME" ]]; then
        log_info "Syncing ${#plugin_state[@]} plugins (base + profile '${CYAN}$PROFILE_NAME${NC}')..."
    else
        log_info "Syncing ${#plugin_state[@]} plugins (base)..."
    fi

    # Read current enabled/disabled states from `omarchy plugin list` when available
    declare -A local_state=()
    if command -v omarchy &>/dev/null; then
        local line id st src _rest
        while IFS= read -r line; do
            read -r id st src _rest <<< "$line"
            [[ "$id" == "ID" || -z "$id" ]] && continue
            if [[ "$st" == "enabled" || "$st" == "disabled" ]]; then
                local_state["$id"]="$st"
            fi
        done < <(omarchy plugin list 2>/dev/null || true)
    fi

    local plugins_dir="$HOME/.config/omarchy/plugins"
    local sorted_ids=()
    mapfile -t sorted_ids < <(printf '%s\n' "${!plugin_state[@]}" | sort)

    local installed_count=0
    local toggled_count=0
    local ok_count=0
    local local_warn_count=0
    local id desired_state src origin

    for id in "${sorted_ids[@]}"; do
        desired_state="${plugin_state[$id]}"
        src="${plugin_source[$id]}"
        origin="${plugin_origin[$id]}"

        local is_present=false
        if [[ -d "$plugins_dir/$id" ]]; then
            is_present=true
        fi

        if [[ "$is_present" == "false" ]]; then
            if [[ "$src" == "local" ]]; then
                log_warn "$id ($origin) is a local non-git plugin and is not installed; install manually."
                local_warn_count=$((local_warn_count + 1))
                continue
            fi

            log_info "Installing $id from $src ($origin)..."
            if [[ "$desired_state" == "enabled" ]]; then
                run_cmd omarchy plugin add "$src" --enable --yes
            else
                run_cmd omarchy plugin add "$src" --yes
                run_cmd omarchy plugin disable "$id"
            fi
            installed_count=$((installed_count + 1))
            continue
        fi

        local cur_state="${local_state[$id]:-unknown}"
        if [[ "$cur_state" == "$desired_state" ]]; then
            ok_count=$((ok_count + 1))
            continue
        fi

        if [[ "$desired_state" == "enabled" ]]; then
            log_info "Enabling $id (currently $cur_state)..."
            run_cmd omarchy plugin enable "$id"
            toggled_count=$((toggled_count + 1))
        elif [[ "$desired_state" == "disabled" ]]; then
            log_info "Disabling $id (currently $cur_state)..."
            run_cmd omarchy plugin disable "$id"
            toggled_count=$((toggled_count + 1))
        else
            log_warn "Unknown state '$desired_state' for plugin '$id' (expected enabled|disabled|skip)."
        fi
    done

    log_success "Plugin sync complete: $ok_count already matched, $installed_count installed, $toggled_count state updated, $local_warn_count local manual."
}

main
