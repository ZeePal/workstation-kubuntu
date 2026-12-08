#!/usr/bin/env bash
# Shared assertion helpers sourced automatically by tests/vm_test for each role test.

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
