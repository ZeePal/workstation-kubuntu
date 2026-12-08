#!/usr/bin/env bash
# Shared assertion helpers sourced automatically by scripts/run_role_tests for each role test.

readonly TEST_SKIP_EXIT_CODE=77

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

skip() {
    echo "SKIP: $*"
    exit "$TEST_SKIP_EXIT_CODE"
}

assert_cmd() {
    local cmd="$1"
    command -v "$cmd" >/dev/null 2>&1 || fail "command not found: ${cmd}"
}

assert_file() {
    local path="$1"
    [[ -f "$path" ]] || fail "file not found: ${path}"
}

assert_executable() {
    local path="$1"
    [[ -x "$path" ]] || fail "not executable: ${path}"
}

assert_dir() {
    local path="$1"
    [[ -d "$path" ]] || fail "directory not found: ${path}"
}

assert_symlink() {
    local path="$1"
    [[ -L "$path" ]] || fail "symlink not found: ${path}"
}

assert_service_active() {
    local unit="$1"
    systemctl is-active --quiet "$unit" || fail "systemd unit not active: ${unit}"
}

assert_user_service_active() {
    local unit="$1"
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        systemctl --user is-active --quiet "$unit" || fail "systemd user unit not active: ${unit}"
}

assert_user_service_enabled() {
    local unit="$1"
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
        systemctl --user is-enabled --quiet "$unit" || fail "systemd user unit not enabled: ${unit}"
}

assert_dpkg_installed() {
    local pkg="$1"
    local status
    status="$(dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null || true)"
    [[ "$status" == "install ok installed" ]] || fail "dpkg package not installed: ${pkg} (status='${status}')"
}

assert_file_contains() {
    local needle="$1"
    local path="$2"
    assert_file "$path"
    grep -Fq -- "$needle" "$path" || fail "expected '${needle}' in ${path}"
}

assert_output_contains() {
    local needle="$1"
    shift
    local out
    if ! out="$("$@" 2>&1)"; then
        fail "command failed: $* (${out})"
    fi
    if [[ "$out" != *"$needle"* ]]; then
        fail "expected '${needle}' in output of '$*', got: ${out}"
    fi
}
