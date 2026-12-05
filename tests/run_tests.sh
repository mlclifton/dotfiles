#!/usr/bin/env bash

set -euo pipefail

# --- Test Environment Setup ---
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR=$(mktemp -d /tmp/dotfiles_test.XXXXXX)
FAKE_HOME="$TEST_DIR/home"
FAKE_REPO="$TEST_DIR/repo"
DOT_CLI="$FAKE_REPO/mydotsetup"

# Colors for test output
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'

log_test() { echo -e "${GREEN}[TEST]${NC} $1"; }
log_fail() { echo -e "${RED}[FAIL]${NC} $1"; exit 1; }

# Helper to run `dot` in the isolated fake environment
run_dot() {
    HOME="$FAKE_HOME" DOTFILES_PROFILE="" \
        OMARCHY_STOCK_CONFIG_DIR="$TEST_DIR/stock_omarchy" \
        SYSTEM_APPS_DIR="$TEST_DIR/sys_apps" \
        "$DOT_CLI" "$@"
}

reset_env() {
    rm -rf "$FAKE_HOME" "$FAKE_REPO" "$TEST_DIR/bin" "$TEST_DIR/stock_omarchy" "$TEST_DIR/sys_apps"
    mkdir -p "$FAKE_HOME" "$FAKE_REPO/configs" "$FAKE_REPO/profiles" "$FAKE_REPO/plugins"
    cp "$REPO_ROOT/mydotsetup" "$DOT_CLI"
    chmod +x "$DOT_CLI"
}

cleanup() {
    rm -rf "$TEST_DIR"
}
trap cleanup EXIT

# --- Test Scenarios ---

test_fresh_install() {
    reset_env
    log_test "Running Fresh Install test..."

    mkdir -p "$FAKE_REPO/configs/zsh"
    echo "export TEST_VAR=1" > "$FAKE_REPO/configs/zsh/.zshrc"

    run_dot install --yes

    if [[ -L "$FAKE_HOME/.zshrc" ]] && [[ "$(readlink "$FAKE_HOME/.zshrc")" == "$FAKE_REPO/configs/zsh/.zshrc" ]]; then
        log_test "SUCCESS: .zshrc symlinked correctly."
    else
        log_fail "FAILED: .zshrc not symlinked correctly."
    fi
}

test_backup_existing() {
    reset_env
    log_test "Running Backup Existing test..."

    echo "original content" > "$FAKE_HOME/.gitconfig"

    mkdir -p "$FAKE_REPO/configs/git"
    echo "[user]" > "$FAKE_REPO/configs/git/.gitconfig"

    echo "o" | run_dot install

    if [[ -L "$FAKE_HOME/.gitconfig" ]] && [[ -f "$FAKE_HOME/.gitconfig.bak" ]]; then
        log_test "SUCCESS: Existing file backed up and replaced by symlink."
    else
        log_fail "FAILED: Backup logic failed."
    fi
}

test_dry_run() {
    reset_env
    log_test "Running Dry Run test..."

    mkdir -p "$FAKE_REPO/configs/tmux"
    echo "set -g prefix C-a" > "$FAKE_REPO/configs/tmux/.tmux.conf"

    run_dot install --dry-run --yes

    if [[ ! -e "$FAKE_HOME/.tmux.conf" ]]; then
        log_test "SUCCESS: Dry run made no changes."
    else
        log_fail "FAILED: Dry run modified the filesystem."
    fi
}

test_idempotency() {
    reset_env
    log_test "Running Idempotency test..."

    mkdir -p "$FAKE_REPO/configs/zsh"
    echo "export TEST_VAR=1" > "$FAKE_REPO/configs/zsh/.zshrc"
    mkdir -p "$FAKE_REPO/configs/git"
    echo "[user]" > "$FAKE_REPO/configs/git/.gitconfig"

    run_dot install --yes

    if [[ ! -L "$FAKE_HOME/.zshrc" ]] || [[ "$(readlink "$FAKE_HOME/.zshrc")" != "$FAKE_REPO/configs/zsh/.zshrc" ]]; then
        log_fail "FAILED: First run didn't create correct symlink for .zshrc."
    fi

    sleep 1
    run_dot install --yes

    if [[ ! -L "$FAKE_HOME/.zshrc" ]] || [[ "$(readlink "$FAKE_HOME/.zshrc")" != "$FAKE_REPO/configs/zsh/.zshrc" ]]; then
        log_fail "FAILED: Second run broke the .zshrc symlink."
    fi

    if [[ ! -L "$FAKE_HOME/.gitconfig" ]] || [[ "$(readlink "$FAKE_HOME/.gitconfig")" != "$FAKE_REPO/configs/git/.gitconfig" ]]; then
        log_fail "FAILED: Second run broke the .gitconfig symlink."
    fi

    local bak_count
    bak_count=$(find "$FAKE_HOME" -name "*.bak" 2>/dev/null | wc -l)
    if [[ "$bak_count" -ne 0 ]]; then
        log_fail "FAILED: Second run created unnecessary .bak files."
    fi

    local snapshot_count
    snapshot_count=$(ls -1 "$FAKE_HOME"/.dotfiles_backup_*.tar.gz 2>/dev/null | wc -l)
    if [[ "$snapshot_count" -lt 1 ]]; then
        log_fail "FAILED: Expected at least 1 snapshot from second run, found $snapshot_count."
    fi

    log_test "SUCCESS: Idempotent across multiple runs."
}

test_conflict_keep_local() {
    reset_env
    log_test "Running Conflict: Keep Local test..."

    echo "user change" > "$FAKE_HOME/.zshrc"

    mkdir -p "$FAKE_REPO/configs/zsh"
    echo "repo version" > "$FAKE_REPO/configs/zsh/.zshrc"

    echo "k" | run_dot install

    if [[ -L "$FAKE_HOME/.zshrc" ]] && [[ "$(cat "$FAKE_REPO/configs/zsh/.zshrc")" == "user change" ]]; then
        log_test "SUCCESS: Repository updated with local version."
    else
        log_fail "FAILED: Keep Local logic failed."
    fi
}

test_path_restricted_install() {
    reset_env
    log_test "Running Path Restricted Install test..."

    mkdir -p "$FAKE_REPO/configs/zsh"
    echo "export TEST=1" > "$FAKE_REPO/configs/zsh/.zshrc"

    mkdir -p "$FAKE_REPO/configs/nvim/.config/nvim"
    echo "set number" > "$FAKE_REPO/configs/nvim/.config/nvim/init.vim"

    mkdir -p "$FAKE_HOME/.config"

    run_dot install --yes "$FAKE_HOME/.config"

    if [[ -L "$FAKE_HOME/.zshrc" || -e "$FAKE_HOME/.zshrc" ]]; then
        log_fail "FAILED: .zshrc should NOT be linked when restriction is active."
    fi

    if [[ -L "$FAKE_HOME/.config/nvim/init.vim" ]] && [[ "$(readlink "$FAKE_HOME/.config/nvim/init.vim")" == "$FAKE_REPO/configs/nvim/.config/nvim/init.vim" ]]; then
        log_test "SUCCESS: Restricted install only processed target path."
    else
        log_fail "FAILED: init.vim not linked correctly."
    fi
}

test_multi_file_import() {
    reset_env
    log_test "Running Multi-File Import test..."

    mkdir -p "$TEST_DIR/bin"
    cat << 'EOF' > "$TEST_DIR/bin/fzf"
#!/bin/bash
if [[ -f "$MOCK_FZF_FILE" ]]; then
    cat "$MOCK_FZF_FILE"
fi
EOF
    chmod +x "$TEST_DIR/bin/fzf"
    export MOCK_FZF_FILE="$TEST_DIR/fzf_selection.txt"

    echo "content1" > "$FAKE_HOME/file1"
    mkdir -p "$FAKE_HOME/.local/share/applications"
    echo "[Desktop Entry]" > "$FAKE_HOME/.local/share/applications/custom.desktop"

    echo "$FAKE_HOME/file1" > "$MOCK_FZF_FILE"
    echo "$FAKE_HOME/.local/share/applications/custom.desktop" >> "$MOCK_FZF_FILE"

    (cd "$FAKE_REPO" && git init -q && git config user.email "test@example.com" && git config user.name "Test User")

    echo -e "c\ntestcat\n" | PATH="$TEST_DIR/bin:$PATH" run_dot add

    if [[ ! -f "$FAKE_REPO/configs/testcat/file1" ]] || [[ ! -f "$FAKE_REPO/configs/testcat/.local/share/applications/custom.desktop" ]]; then
        log_fail "FAILED: Files (including .local/share/applications) not copied to repo."
    fi

    if [[ -L "$FAKE_HOME/file1" ]]; then
        log_fail "FAILED: Files were symlinked by add (should be handled by install)."
    fi

    local commit_count
    commit_count=$(git -C "$FAKE_REPO" log --oneline | grep -c "Add .* to testcat configs")
    if [[ "$commit_count" -ne 2 ]]; then
        log_fail "FAILED: Expected 2 commits, found $commit_count."
    fi

    echo "$FAKE_HOME/file1" > "$MOCK_FZF_FILE"
    echo -e "c\nhypr\n" | PATH="$TEST_DIR/bin:$PATH" run_dot add --profile laptop

    if [[ ! -f "$FAKE_REPO/profiles/laptop/configs/hypr/file1" ]]; then
        log_fail "FAILED: Profile import did not place file under profiles/laptop/configs/hypr/."
    fi

    log_test "SUCCESS: Multi-file import, .local/share/applications support, and profile import verified."
}

test_profile_override() {
    reset_env
    log_test "Running Profile Override test..."

    mkdir -p "$FAKE_REPO/configs/shell" "$FAKE_REPO/configs/hypr/.config/hypr"
    echo "base bashrc" > "$FAKE_REPO/configs/shell/.bashrc"
    echo "base input" > "$FAKE_REPO/configs/hypr/.config/hypr/input.lua"

    mkdir -p "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr"
    echo "laptop touchpad input" > "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr/input.lua"
    echo "laptop power" > "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr/laptop.lua"

    mkdir -p "$FAKE_REPO/profiles/desktop"

    run_dot install --yes --profile laptop

    if [[ "$(readlink "$FAKE_HOME/.bashrc")" != "$FAKE_REPO/configs/shell/.bashrc" ]]; then
        log_fail "FAILED: Base .bashrc not linked under laptop profile."
    fi
    if [[ "$(readlink "$FAKE_HOME/.config/hypr/input.lua")" != "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr/input.lua" ]]; then
        log_fail "FAILED: Profile input.lua did not override base input.lua."
    fi
    if [[ "$(readlink "$FAKE_HOME/.config/hypr/laptop.lua")" != "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr/laptop.lua" ]]; then
        log_fail "FAILED: Profile-only laptop.lua not linked."
    fi

    if run_dot install --yes --profile nonexistent &>/dev/null; then
        log_fail "FAILED: Expected nonexistent profile to fail."
    fi

    local profiles_out
    profiles_out="$(run_dot profiles)"
    if ! grep -q "laptop" <<< "$profiles_out" || ! grep -q "desktop" <<< "$profiles_out"; then
        log_fail "FAILED: 'dot profiles' did not list desktop and laptop."
    fi

    log_test "SUCCESS: Profile layering, override precedence, and listing verified."
}

test_diff_command() {
    reset_env
    log_test "Running 'dot diff' test..."

    mkdir -p "$FAKE_REPO/configs/shell" "$FAKE_REPO/configs/hypr/.config/hypr"
    echo "bashrc content" > "$FAKE_REPO/configs/shell/.bashrc"
    echo "bindings base" > "$FAKE_REPO/configs/hypr/.config/hypr/bindings.lua"
    echo "missing file" > "$FAKE_REPO/configs/shell/.bash_profile"

    mkdir -p "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr"
    echo "bindings laptop" > "$FAKE_REPO/profiles/laptop/configs/hypr/.config/hypr/bindings.lua"

    cat << 'EOF' > "$FAKE_REPO/plugins/omarchy-plugins.txt"
plug.one   enabled   https://example.com/one.git
plug.two   disabled  https://example.com/two.git
plug.three enabled   https://example.com/three.git
EOF

    mkdir -p "$TEST_DIR/bin"
    cat << 'EOF' > "$TEST_DIR/bin/omarchy"
#!/bin/bash
if [[ "$1" == "plugin" && "$2" == "list" ]]; then
    echo "ID          STATE     SOURCE      KINDS  NAME"
    echo "plug.one    enabled   third-party widget One"
    echo "plug.two    enabled   third-party widget Two"
    echo "plug.extra  enabled   third-party widget Extra"
fi
EOF
    chmod +x "$TEST_DIR/bin/omarchy"

    ln -s "$FAKE_REPO/configs/shell/.bashrc" "$FAKE_HOME/.bashrc"
    mkdir -p "$FAKE_HOME/.config/hypr"
    echo "bindings local edit" > "$FAKE_HOME/.config/hypr/bindings.lua"
    mkdir -p "$FAKE_HOME/.config/omarchy/plugins/plug.one" \
             "$FAKE_HOME/.config/omarchy/plugins/plug.two" \
             "$FAKE_HOME/.config/omarchy/plugins/plug.extra"

    mkdir -p "$TEST_DIR/stock_omarchy/foo" "$FAKE_HOME/.config/foo"
    echo "stock" > "$TEST_DIR/stock_omarchy/foo/bar.conf"
    echo "custom" > "$FAKE_HOME/.config/foo/bar.conf"

    local output status=0
    output="$(PATH="$TEST_DIR/bin:$PATH" run_dot diff --profile laptop --verbose 2>&1)" || status=$?

    if [[ "$status" -ne 1 ]]; then
        log_fail "FAILED: Expected 'dot diff' exit code 1 when differences exist, got $status."
    fi

    for expected in "\[LINKED\]" "\[DRIFT\]" "\[MISSING\]" "\[STATE\]" "\[EXTRA\]" "\[UNTRACKED\]" "profile:laptop"; do
        if ! grep -qE "$expected" <<< "$output"; then
            echo "$output"
            log_fail "FAILED: 'dot diff' output missing expected marker: $expected"
        fi
    done

    echo "bindings laptop" > "$FAKE_HOME/.config/hypr/bindings.lua"
    echo "missing file" > "$FAKE_HOME/.bash_profile"
    rm -rf "$FAKE_HOME/.config/omarchy/plugins/plug.extra"
    mkdir -p "$FAKE_HOME/.config/omarchy/plugins/plug.three"
    cat << 'EOF' > "$TEST_DIR/bin/omarchy"
#!/bin/bash
if [[ "$1" == "plugin" && "$2" == "list" ]]; then
    echo "ID          STATE     SOURCE      KINDS  NAME"
    echo "plug.one    enabled   third-party widget One"
    echo "plug.two    disabled  third-party widget Two"
    echo "plug.three  enabled   third-party widget Three"
fi
EOF
    chmod +x "$TEST_DIR/bin/omarchy"

    status=0
    output="$(PATH="$TEST_DIR/bin:$PATH" run_dot diff --profile laptop --no-untracked 2>&1)" || status=$?
    if [[ "$status" -ne 0 ]]; then
        echo "$output"
        log_fail "FAILED: Expected 'dot diff' exit code 0 when machine matches repo, got $status."
    fi

    log_test "SUCCESS: 'dot diff' accurately reports config, plugin, profile, and untracked diffs."
}

test_plugins_layered() {
    reset_env
    log_test "Running Layered Plugins test..."

    cat << 'EOF' > "$FAKE_REPO/plugins/omarchy-plugins.txt"
plug.base    enabled   https://example.com/base.git
plug.drop    enabled   https://example.com/drop.git
plug.toggle  enabled   https://example.com/toggle.git
EOF

    mkdir -p "$FAKE_REPO/profiles/laptop/plugins"
    cat << 'EOF' > "$FAKE_REPO/profiles/laptop/plugins/omarchy-plugins.txt"
plug.drop    skip
plug.toggle  disabled
plug.laptop  enabled   https://example.com/laptop.git
EOF

    mkdir -p "$FAKE_HOME/.config/omarchy/plugins/plug.toggle"

    local output
    output="$(run_dot plugins --profile laptop --dry-run 2>&1)"

    if grep -q "drop.git" <<< "$output"; then
        echo "$output"
        log_fail "FAILED: Skipped plugin plug.drop should not be installed in laptop profile."
    fi
    if ! grep -q "omarchy plugin add https://example.com/base.git --enable --yes" <<< "$output"; then
        echo "$output"
        log_fail "FAILED: Base plugin not scheduled for install."
    fi
    if ! grep -q "omarchy plugin add https://example.com/laptop.git --enable --yes" <<< "$output"; then
        echo "$output"
        log_fail "FAILED: Profile plugin not scheduled for install."
    fi
    if ! grep -q "omarchy plugin disable plug.toggle" <<< "$output"; then
        echo "$output"
        log_fail "FAILED: Overridden disabled plugin not scheduled to disable."
    fi

    log_test "SUCCESS: Layered plugin manifest resolution and dry-run verified."
}

test_symlink_invocation() {
    reset_env
    log_test "Running Symlink Invocation test..."

    mkdir -p "$FAKE_REPO/configs/shell" "$FAKE_HOME/.local/bin"
    echo "export SYMLINK_OK=1" > "$FAKE_REPO/configs/shell/.bashrc"
    ln -s "$DOT_CLI" "$FAKE_HOME/.local/bin/mydotsetup"

    HOME="$FAKE_HOME" DOTFILES_PROFILE="" "$FAKE_HOME/.local/bin/mydotsetup" install --yes

    if [[ -L "$FAKE_HOME/.bashrc" ]] && [[ "$(readlink "$FAKE_HOME/.bashrc")" == "$FAKE_REPO/configs/shell/.bashrc" ]]; then
        log_test "SUCCESS: Invoking 'mydotsetup' via symlink resolves repo root correctly."
    else
        log_fail "FAILED: Symlinked 'mydotsetup' binary failed to resolve repo root."
    fi
}

TESTS=(
    test_fresh_install
    test_backup_existing
    test_conflict_keep_local
    test_dry_run
    test_idempotency
    test_path_restricted_install
    test_multi_file_import
    test_profile_override
    test_diff_command
    test_plugins_layered
    test_symlink_invocation
)

declare -A TEST_SPECS
TEST_SPECS[test_fresh_install]="Fresh install should create symlinks for repo configs that don't exist in HOME."
TEST_SPECS[test_backup_existing]="Installing should backup existing HOME files before replacing them with symlinks."
TEST_SPECS[test_conflict_keep_local]="Installing with 'keep' should update the repository with the local file content."
TEST_SPECS[test_dry_run]="Dry run should report intended changes without modifying the filesystem."
TEST_SPECS[test_idempotency]="Running install multiple times should be safe and produce the same result."
TEST_SPECS[test_path_restricted_install]="Restricted install should only process files within the specified target path."
TEST_SPECS[test_multi_file_import]="Importing multiple files should support .local/share/applications and profiles."
TEST_SPECS[test_profile_override]="Profile configs should layer over base configs with profile precedence."
TEST_SPECS[test_diff_command]="'dot diff' should report config drift, missing files, plugin diffs, and untracked overrides."
TEST_SPECS[test_plugins_layered]="'dot plugins' should layer profile plugin overrides and skips over base manifest."
TEST_SPECS[test_symlink_invocation]="Symlinking 'mydotsetup' into PATH (e.g. ~/.local/bin/mydotsetup) should resolve the repo root."

declare -A TEST_DESCS
TEST_DESCS[test_fresh_install]="Creates a dummy config in a fake repo and runs 'dot install'. Verifies the symlink is created in a fake HOME."
TEST_DESCS[test_backup_existing]="Creates a file in fake HOME, runs 'dot install' in overwrite mode. Verifies a .bak file is created."
TEST_DESCS[test_conflict_keep_local]="Creates different versions of a file in HOME and repo, runs 'dot install' in keep mode. Verifies repo content matches HOME."
TEST_DESCS[test_dry_run]="Runs 'dot install --dry-run' and verifies no files are created or modified in fake HOME."
TEST_DESCS[test_idempotency]="Runs 'dot install' twice in succession to ensure it doesn't crash or create redundant backups/links."
TEST_DESCS[test_path_restricted_install]="Sets up files in multiple directories but runs 'dot install' targeting only one."
TEST_DESCS[test_multi_file_import]="Mocks fzf to import normal and .local/share/applications files into base and laptop profile."
TEST_DESCS[test_profile_override]="Verifies profiles/laptop/configs overrides base configs and 'dot profiles' lists profiles."
TEST_DESCS[test_diff_command]="Exercises 'dot diff' across linked, drifted, missing, plugin state/extra, and untracked Omarchy files."
TEST_DESCS[test_plugins_layered]="Verifies dry-run plugin install/disable/skip behavior with base + laptop profile manifests."
TEST_DESCS[test_symlink_invocation]="Symlinks 'mydotsetup' into fake ~/.local/bin/mydotsetup and verifies it finds the repo and installs configs."

INTERACTIVE=false
if [[ "${1:-}" == "-i" ]] || [[ "${1:-}" == "--interactive" ]]; then
    INTERACTIVE=true
fi

echo -e "\n${GREEN}Starting Test Suite...${NC}"

for i in "${!TESTS[@]}"; do
    test_name="${TESTS[$i]}"

    echo -e "\n======================================================================"
    echo -e "${GREEN}TEST $((i+1))/${#TESTS[@]}: ${test_name}${NC}"
    echo -e "SPEC: ${TEST_SPECS[$test_name]}"
    echo -e "HOW:  ${TEST_DESCS[$test_name]}"
    echo -e "======================================================================\n"

    $test_name

    if [[ "$INTERACTIVE" == "true" ]]; then
        echo -e "\n${GREEN}Test '${test_name}' passed.${NC}"
        if [[ $i -lt $((${#TESTS[@]} - 1)) ]]; then
            read -r -p "Press Enter to proceed to the next test (or 'q' to quit): " choice
            if [[ "$choice" == "q" ]]; then
                echo -e "\n${RED}Test suite terminated by user.${NC}"
                exit 0
            fi
        fi
    fi
done

echo -e "\n${GREEN}ALL ${#TESTS[@]} TESTS PASSED${NC}"
