#!/usr/bin/env bash

# Dotfiles Manager - Main Synchronization Script
# Purpose: Safe, idempotent, profile-aware, and reversible dotfiles management.

set -euo pipefail

# --- Configuration & Constants ---
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGS_DIR="$DOTFILES_DIR/configs"
LOG_FILE="$DOTFILES_DIR/dot-sync.log"

# shellcheck source=lib/common.sh
source "$DOTFILES_DIR/scripts/lib/common.sh"

# --- State Variables ---
DRY_RUN=false
NON_INTERACTIVE=false
COMMAND_INSTALL=false
COMMAND_ADD=false
COMMAND_SYNC=false
COMMAND_PLUGINS=false
COMMAND_LIST_PROFILES=false
EXPLICIT_PROFILE=""
PROFILE_NAME=""

# --- Utilities ---

# Safe execution wrapper
run_cmd() {
    local cmd=("$@")
    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}[DRY-RUN]${NC} ${cmd[*]}"
        return 0
    fi
    "${cmd[@]}"
}

# Interactive prompt utility
confirm() {
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        return 0
    fi

    local prompt="$1"
    local response
    read -r -p "$(echo -e "${YELLOW}[CONFIRM]${NC} $prompt [y/N] ")" response
    case "$response" in
        [yY][eE][sS]|[yY]) return 0 ;;
        *) return 1 ;;
    esac
}

show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS] [PATH]

A robust, symlink-based dotfiles management system with machine profile support.

Options:
  --install              Installs dotfiles (creates symlinks from configs/ + profile to \$HOME).
  --add                  Interactively import new file(s) into the dotfiles repo.
  --plugins              Install/sync Omarchy shell plugins from plugins/omarchy-plugins.txt.
  --sync                 Pulls latest changes from GitHub and/or pushes local repo changes.
  -p, --profile <name>   Apply or import into a machine profile (e.g., laptop, desktop).
                         Use 'none' to force base-only mode.
                         Falls back to \$DOTFILES_PROFILE or ~/.config/dotfiles-profile.
  --list-profiles        List available machine profiles in profiles/.
  --dry-run              Shows what would happen without making any changes.
  -y, --yes              Non-interactive mode (assumes 'yes' to all prompts).
  --help                 Displays this help message.

Arguments:
  [PATH]                 Optional. Restrict --install / --add operations to a specific directory.

Examples:
  $(basename "$0") --install
  $(basename "$0") --install --profile laptop --dry-run
  $(basename "$0") --install --plugins --profile desktop
  $(basename "$0") --add --profile laptop ~/.config/hypr
EOF
}

# --- Core Logic ---

create_snapshot() {
    local files_to_snapshot=("$@")
    if [[ ${#files_to_snapshot[@]} -eq 0 ]]; then
        return 0
    fi

    local snapshot_name="$HOME/.dotfiles_backup_$(date +%s).tar.gz"
    log_info "Creating pre-flight snapshot: $snapshot_name"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}[DRY-RUN]${NC} tar -czf \"$snapshot_name\" -C \"$HOME\" ${files_to_snapshot[*]}"
    else
        local existing_files=()
        local f
        for f in "${files_to_snapshot[@]}"; do
            if [[ -e "$HOME/$f" || -L "$HOME/$f" ]]; then
                existing_files+=("$f")
            fi
        done

        if [[ ${#existing_files[@]} -gt 0 ]]; then
            tar -czf "$snapshot_name" -C "$HOME" "${existing_files[@]}"
        else
            log_info "No existing files to snapshot."
        fi
    fi
}

resolve_conflict() {
    local local_file="$1"
    local repo_file="$2"
    local rel_path="$3"

    echo -e "${YELLOW}Conflict detected for $rel_path${NC}"
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        log_warn "Non-interactive mode: Skipping $rel_path"
        return 1
    fi

    diff -u --color=always "$local_file" "$repo_file" || true

    while true; do
        read -r -p "Action: [K]eep Local, [O]verwrite, [S]kip? " choice
        case "$choice" in
            [kK]*)
                log_info "Keeping local version (updating repository)..."
                run_cmd cp "$local_file" "$repo_file"
                run_cmd rm "$local_file"
                return 0
                ;;
            [oO]*)
                log_info "Overwriting local version (backing up existing)..."
                run_cmd mv "$local_file" "${local_file}.bak"
                return 0
                ;;
            [sS]*)
                log_info "Skipping $rel_path"
                return 1
                ;;
            *) echo "Invalid choice." ;;
        esac
    done
}

link_file() {
    local repo_file="$1"
    local rel_path="$2"
    local source_label="${3:-base}"
    local target_file="$HOME/$rel_path"
    local target_dir
    target_dir="$(dirname "$target_file")"

    if [[ "$source_label" != "base" ]]; then
        log_info "Processing $rel_path (${CYAN}$source_label${NC})..."
    else
        log_info "Processing $rel_path..."
    fi

    if [[ ! -d "$target_dir" ]]; then
        run_cmd mkdir -p "$target_dir"
    fi

    if [[ -L "$target_file" ]]; then
        local current_link
        current_link=$(readlink "$target_file")
        if [[ "$current_link" == "$repo_file" ]]; then
            log_success "$rel_path is already correctly linked."
            return 0
        else
            log_warn "$rel_path is a symlink pointing elsewhere: $current_link"
            if confirm "Replace existing symlink?"; then
                run_cmd rm "$target_file"
            else
                return 0
            fi
        fi
    elif [[ -e "$target_file" ]]; then
        if [[ "$DRY_RUN" == "true" ]] && [[ ! -e "$repo_file" ]]; then
            log_info "$rel_path is a new file (dry-run). Converting to symlink..."
            run_cmd rm "$target_file"
        elif cmp -s "$target_file" "$repo_file"; then
            log_info "$rel_path matches repo version. Converting to symlink..."
            run_cmd rm "$target_file"
        else
            if ! resolve_conflict "$target_file" "$repo_file" "$rel_path"; then
                return 0
            fi
        fi
    fi

    run_cmd ln -s "$repo_file" "$target_file"
    log_success "Linked $rel_path"
}

import_config() {
    log_info "Starting interactive config import..."

    if ! command -v fzf &> /dev/null; then
        log_error "fzf is required for interactive import."
        return 1
    fi

    local dest_configs_dir="$CONFIGS_DIR"
    local commit_scope="configs"
    if [[ -n "$PROFILE_NAME" ]]; then
        dest_configs_dir="$DOTFILES_DIR/profiles/$PROFILE_NAME/configs"
        commit_scope="profile:$PROFILE_NAME configs"
        log_info "Importing into profile '${CYAN}$PROFILE_NAME${NC}' ($dest_configs_dir)"
    fi

    local search_root="${TARGET_PATH:-$HOME}"
    local selected_files=()

    while true; do
        log_info "Searching in: $search_root"

        # Exclude caches, git dirs, SSH keys, and bulky .local/share data EXCEPT .local/share/applications
        if ! mapfile -t selected_files < <(
            find "$search_root" -type f \
                -not -path '*/.git/*' \
                -not -path '*/.cache/*' \
                -not -path '*/.ssh/*' \
                -not -path "$DOTFILES_DIR/*" \
                -not \( -path '*/.local/share/*' -not -path '*/.local/share/applications/*' \) \
            | fzf --multi --prompt="Select config file(s) to import (Tab to multi-select): "
        ); then
            log_warn "No file selected."
            return 0
        fi

        if [[ ${#selected_files[@]} -eq 0 ]]; then
            log_warn "No file selected."
            return 0
        fi

        echo -e "\n${BLUE}Selected files for import:${NC}"
        local f
        for f in "${selected_files[@]}"; do
            echo "  - $f"
        done

        local choice
        read -r -p "$(echo -e "\nAction: [C]ontinue, [R]e-select, [Q]uit? ")" choice
        case "$choice" in
            [cC]*) break ;;
            [rR]*) continue ;;
            *) log_info "Import cancelled."; return 0 ;;
        esac
    done

    log_info "Selected ${#selected_files[@]} files."

    local global_category=""
    local use_global_category=false

    if [[ ${#selected_files[@]} -gt 1 ]]; then
        while true; do
            read -r -p "Enter category name for ALL files (leave empty to prompt individually): " global_category
            if [[ -z "$global_category" ]]; then
                break
            elif [[ "$global_category" =~ ^[a-zA-Z0-9_-]+$ ]]; then
                use_global_category=true
                break
            else
                log_error "Category must be alphanumeric (hyphens and underscores allowed)."
            fi
        done
    fi

    local files_committed=false
    local selected_file

    for selected_file in "${selected_files[@]}"; do
        local rel_path="${selected_file#"$HOME/"}"
        log_info "Processing: $rel_path"

        local category="$global_category"
        if [[ "$use_global_category" == "false" ]]; then
            while [[ -z "$category" ]]; do
                read -r -p "Enter category name for $rel_path (e.g., shell, hypr, omarchy, desktop): " category
                if [[ -n "$category" ]] && [[ ! "$category" =~ ^[a-zA-Z0-9_-]+$ ]]; then
                    log_error "Category must be alphanumeric (hyphens and underscores allowed)."
                    category=""
                fi
            done
        fi

        local target_dir="$dest_configs_dir/$category"
        local repo_file="$target_dir/$rel_path"

        if [[ -e "$repo_file" ]]; then
            log_warn "File already exists in repo: $repo_file"
            if ! confirm "Overwrite repo version?"; then
                if [[ "$use_global_category" == "false" ]]; then category=""; fi
                continue
            fi
        else
            log_info "Adding new file to repository: $rel_path"
        fi

        run_cmd mkdir -p "$(dirname "$repo_file")"
        run_cmd cp "$selected_file" "$repo_file"

        log_info "Staging $rel_path..."
        run_cmd git -C "$DOTFILES_DIR" add "$repo_file"
        run_cmd git -C "$DOTFILES_DIR" commit -m "Add $rel_path to $category $commit_scope"
        files_committed=true

        if [[ "$use_global_category" == "false" ]]; then
            category=""
        fi
    done

    if [[ "$files_committed" == "true" ]]; then
        if git -C "$DOTFILES_DIR" remote get-url origin &>/dev/null; then
            log_info "Pushing all changes to remote..."
            run_cmd git -C "$DOTFILES_DIR" push
        else
            log_info "No remote configured. Use --sync to push later."
        fi
    fi
}

install_dotfiles() {
    if [[ -n "$PROFILE_NAME" ]]; then
        require_profile_exists "$DOTFILES_DIR" "$PROFILE_NAME"
        log_info "Scanning $CONFIGS_DIR + profile '${CYAN}$PROFILE_NAME${NC}' for dotfiles..."
    else
        log_info "Scanning $CONFIGS_DIR for dotfiles..."
    fi

    declare -A file_map=()
    declare -A source_map=()
    collect_layered_configs "$DOTFILES_DIR" "$PROFILE_NAME" file_map source_map

    if [[ ${#file_map[@]} -eq 0 ]]; then
        log_warn "No dotfiles found in $CONFIGS_DIR."
        return 0
    fi

    local sorted_rel_paths=()
    mapfile -t sorted_rel_paths < <(printf '%s\n' "${!file_map[@]}" | sort)

    local filtered_repo_files=()
    local filtered_rel_paths=()
    local filtered_sources=()
    local rel_path

    if [[ -n "$TARGET_PATH" ]]; then
        log_info "Restricting installation to: $TARGET_PATH"
        for rel_path in "${sorted_rel_paths[@]}"; do
            local full_target_path="$HOME/$rel_path"
            if [[ "$full_target_path" == "$TARGET_PATH" || "$full_target_path" == "$TARGET_PATH/"* ]]; then
                filtered_repo_files+=("${file_map[$rel_path]}")
                filtered_rel_paths+=("$rel_path")
                filtered_sources+=("${source_map[$rel_path]}")
            fi
        done
    else
        for rel_path in "${sorted_rel_paths[@]}"; do
            filtered_repo_files+=("${file_map[$rel_path]}")
            filtered_rel_paths+=("$rel_path")
            filtered_sources+=("${source_map[$rel_path]}")
        done
    fi

    if [[ ${#filtered_repo_files[@]} -eq 0 ]]; then
        log_info "No dotfiles match the criteria/path."
        return 0
    fi

    create_snapshot "${filtered_rel_paths[@]}"

    local i
    for i in "${!filtered_repo_files[@]}"; do
        link_file "${filtered_repo_files[$i]}" "${filtered_rel_paths[$i]}" "${filtered_sources[$i]}"
    done
}

install_plugins() {
    local plugin_script="$DOTFILES_DIR/scripts/install-plugins.sh"
    if [[ ! -x "$plugin_script" ]]; then
        log_error "Plugin installer script not found or not executable: $plugin_script"
        return 1
    fi

    local args=()
    if [[ -n "$EXPLICIT_PROFILE" ]]; then
        args+=(--profile "$EXPLICIT_PROFILE")
    fi
    if [[ "$DRY_RUN" == "true" ]]; then
        args+=(--dry-run)
    fi
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        args+=(--yes)
    fi

    "$plugin_script" "${args[@]}"
}

sync_git() {
    log_info "Synchronizing with remote repository..."

    log_info "Pulling latest changes..."
    run_cmd git -C "$DOTFILES_DIR" pull --ff-only

    log_info "Staging repository changes..."
    local stage_paths=()
    local candidate
    for candidate in configs profiles plugins NOTES.md; do
        if [[ -e "$DOTFILES_DIR/$candidate" ]]; then
            stage_paths+=("$candidate")
        fi
    done

    if [[ ${#stage_paths[@]} -gt 0 ]]; then
        run_cmd git -C "$DOTFILES_DIR" add "${stage_paths[@]}"
    fi

    if git -C "$DOTFILES_DIR" diff --cached --quiet; then
        log_info "No local changes to commit."
    else
        run_cmd git -C "$DOTFILES_DIR" commit -m "Auto-sync: $(date)"
        log_info "Pushing changes..."
        run_cmd git -C "$DOTFILES_DIR" push
    fi
}

# --- Argument Parsing ---

if [[ $# -eq 0 ]]; then
    show_help
    exit 0
fi

TARGET_PATH=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --install)        COMMAND_INSTALL=true; shift ;;
        --add)            COMMAND_ADD=true; shift ;;
        --plugins)        COMMAND_PLUGINS=true; shift ;;
        --sync)           COMMAND_SYNC=true; shift ;;
        --list-profiles)  COMMAND_LIST_PROFILES=true; shift ;;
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
        --dry-run)        DRY_RUN=true; shift ;;
        -y|--yes)         NON_INTERACTIVE=true; shift ;;
        --help|-h)        show_help; exit 0 ;;
        -*)               log_error "Unknown option: $1"; show_help; exit 1 ;;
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
    TARGET_PATH=$(cd "$TARGET_PATH" && pwd)
    log_info "Targeting specific path: $TARGET_PATH"
fi

# --- Main ---

main() {
    trap 'log_warn "Interrupted. Restore from snapshot in ~/.dotfiles_backup_*.tar.gz if needed."' INT TERM

    if [[ "$COMMAND_LIST_PROFILES" == "true" ]]; then
        local profiles
        profiles="$(list_available_profiles "$DOTFILES_DIR")"
        if [[ -z "$profiles" ]]; then
            log_info "No profiles defined under $DOTFILES_DIR/profiles/."
        else
            log_info "Available profiles:"
            while IFS= read -r p; do
                echo "  - $p"
            done <<< "$profiles"
        fi
        exit 0
    fi

    resolve_profile "$EXPLICIT_PROFILE"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "Running in DRY RUN mode. No changes will be made."
    fi

    if [[ -n "$PROFILE_NAME" ]]; then
        log_info "Active profile: ${CYAN}$PROFILE_NAME${NC}"
    fi

    if [[ "$COMMAND_ADD" == "true" ]]; then
        import_config
    fi

    if [[ "$COMMAND_INSTALL" == "true" ]]; then
        install_dotfiles
    fi

    if [[ "$COMMAND_PLUGINS" == "true" ]]; then
        install_plugins
    fi

    if [[ "$COMMAND_SYNC" == "true" ]]; then
        sync_git
    fi

    log_success "Operation completed successfully."
}

main
