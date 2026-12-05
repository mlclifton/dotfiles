#!/usr/bin/env bash

# Shared utilities for Dotfiles Manager scripts.
# Sourced by dot-sync.sh, diff-to-repo.sh, and install-plugins.sh.

# --- UI & Logging ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
DIM='\033[2m'
BOLD='\033[1m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $1" >&2; }

# --- Profile Helpers ---

validate_profile_name() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
        log_error "Invalid profile name '$name'. Use only letters, numbers, hyphens, and underscores."
        return 1
    fi
}

list_available_profiles() {
    local dotfiles_dir="$1"
    local profiles_dir="$dotfiles_dir/profiles"
    if [[ ! -d "$profiles_dir" ]]; then
        return 0
    fi
    find "$profiles_dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
}

# Resolves effective profile into PROFILE_NAME:
# Priority: explicit --profile > DOTFILES_PROFILE env > ~/.config/dotfiles-profile
# Passing "--profile none" forces base-only mode.
resolve_profile() {
    local explicit_profile="${1:-}"
    local profile_file="$HOME/.config/dotfiles-profile"

    if [[ "$explicit_profile" == "none" ]]; then
        PROFILE_NAME=""
        return 0
    fi

    if [[ -n "$explicit_profile" ]]; then
        PROFILE_NAME="$explicit_profile"
    elif [[ -n "${DOTFILES_PROFILE:-}" ]]; then
        if [[ "$DOTFILES_PROFILE" == "none" ]]; then
            PROFILE_NAME=""
            return 0
        fi
        PROFILE_NAME="$DOTFILES_PROFILE"
    elif [[ -f "$profile_file" ]]; then
        PROFILE_NAME="$(head -n 1 "$profile_file" | tr -d '[:space:]')"
        if [[ "$PROFILE_NAME" == "none" ]]; then
            PROFILE_NAME=""
            return 0
        fi
    else
        PROFILE_NAME=""
    fi

    if [[ -n "$PROFILE_NAME" ]]; then
        validate_profile_name "$PROFILE_NAME"
    fi
}

# Ensures a requested profile directory exists (used by install/diff/plugins).
require_profile_exists() {
    local dotfiles_dir="$1"
    local profile_name="$2"
    if [[ -z "$profile_name" ]]; then
        return 0
    fi
    if [[ ! -d "$dotfiles_dir/profiles/$profile_name" ]]; then
        local available
        available="$(list_available_profiles "$dotfiles_dir" | paste -sd ', ' - || true)"
        log_error "Profile '$profile_name' not found in $dotfiles_dir/profiles/."
        if [[ -n "$available" ]]; then
            log_info "Available profiles: $available"
        fi
        return 1
    fi
}

# --- Layered Config Resolution ---

# Collects files from base configs/ and optional profiles/<profile>/configs/.
# Profile files with the same relative path override base files.
# Populates associative arrays passed by name:
#   $3 -> map_repo_file[rel_path] = absolute repo file path
#   $4 -> map_source[rel_path]    = "base" or "profile:<name>"
collect_layered_configs() {
    local dotfiles_dir="$1"
    local profile_name="$2"
    local -n _out_files="$3"
    local -n _out_sources="$4"

    local base_configs="$dotfiles_dir/configs"
    local category_dir repo_file rel_path

    if [[ -d "$base_configs" ]]; then
        while IFS= read -r -d '' category_dir; do
            while IFS= read -r -d '' repo_file; do
                rel_path="${repo_file#"$category_dir/"}"
                _out_files["$rel_path"]="$repo_file"
                _out_sources["$rel_path"]="base"
            done < <(find "$category_dir" -type f -print0 | sort -z)
        done < <(find "$base_configs" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)
    fi

    if [[ -n "$profile_name" ]]; then
        local profile_configs="$dotfiles_dir/profiles/$profile_name/configs"
        if [[ -d "$profile_configs" ]]; then
            while IFS= read -r -d '' category_dir; do
                while IFS= read -r -d '' repo_file; do
                    rel_path="${repo_file#"$category_dir/"}"
                    _out_files["$rel_path"]="$repo_file"
                    _out_sources["$rel_path"]="profile:$profile_name"
                done < <(find "$category_dir" -type f -print0 | sort -z)
            done < <(find "$profile_configs" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)
        fi
    fi
}

# --- Layered Plugin Manifest Resolution ---

# Parses a single manifest file into the provided associative arrays.
_parse_plugin_manifest_file() {
    local manifest_file="$1"
    local origin="$2"
    local -n _p_state="$3"
    local -n _p_source="$4"
    local -n _p_origin="$5"

    [[ -f "$manifest_file" ]] || return 0

    local line id state source
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Strip inline comments and trim leading/trailing whitespace
        line="${line%%#*}"
        line="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        [[ -z "$line" ]] && continue

        read -r id state source <<< "$line"
        [[ -z "${id:-}" || -z "${state:-}" ]] && continue

        if [[ "$state" == "skip" || "$state" == "remove" ]]; then
            unset "_p_state[$id]" "_p_source[$id]" "_p_origin[$id]"
            continue
        fi

        _p_state["$id"]="$state"
        if [[ -n "${source:-}" ]]; then
            _p_source["$id"]="$source"
        elif [[ -z "${_p_source[$id]:-}" ]]; then
            _p_source["$id"]="local"
        fi
        _p_origin["$id"]="$origin"
    done < "$manifest_file"
}

# Loads base plugins/omarchy-plugins.txt and overlays profiles/<profile>/plugins/omarchy-plugins.txt.
# Populates associative arrays passed by name:
#   $3 -> plugin_state[id]  = "enabled" | "disabled"
#   $4 -> plugin_source[id] = git URL or "local"
#   $5 -> plugin_origin[id] = "base" | "profile:<name>"
load_layered_plugins() {
    local dotfiles_dir="$1"
    local profile_name="$2"
    local -n _out_state="$3"
    local -n _out_source="$4"
    local -n _out_origin="$5"

    _parse_plugin_manifest_file \
        "$dotfiles_dir/plugins/omarchy-plugins.txt" \
        "base" \
        "$3" "$4" "$5"

    if [[ -n "$profile_name" ]]; then
        _parse_plugin_manifest_file \
            "$dotfiles_dir/profiles/$profile_name/plugins/omarchy-plugins.txt" \
            "profile:$profile_name" \
            "$3" "$4" "$5"
    fi
}
