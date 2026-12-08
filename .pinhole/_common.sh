#!/usr/bin/env bash
# Shared helpers for .pinhole VirtualBox scripts.

readonly VM_NAME_PREFIX="${VM_NAME_PREFIX:-test-workstation-kubuntu}"
readonly DEFAULT_VM_VERSION="${VM_VERSION:-24.04}"
# shellcheck disable=SC2034 # Used by .pinhole scripts that source _common.sh.
readonly VM_GUEST_USER="zptest"
readonly VM_GUEST_PASS="test"

require_vboxmanage() {
    if ! command -v VBoxManage >/dev/null 2>&1; then
        echo "ERROR: VBoxManage not found in PATH" >&2
        exit 1
    fi
}

resolve_vm_name() {
    local version="${1:-$DEFAULT_VM_VERSION}"
    if [[ ! "$version" =~ ^[0-9]{2}\.[0-9]{2}$ ]]; then
        echo "ERROR: invalid VM version '${version}' (expected NN.NN, e.g. 24.04)" >&2
        exit 1
    fi
    printf '%s-%s\n' "$VM_NAME_PREFIX" "$version"
}

get_vm_state() {
    local vm_name="$1"
    local info line
    if ! info="$(VBoxManage showvminfo "$vm_name" --machinereadable 2>/dev/null)"; then
        echo "ERROR: VM '${vm_name}' is not registered in VirtualBox" >&2
        exit 1
    fi
    while IFS= read -r line; do
        if [[ "$line" == VMState=\"*\" ]]; then
            line="${line#VMState=\"}"
            printf '%s\n' "${line%\"}"
            return 0
        fi
    done <<< "$info"
    echo "ERROR: could not determine VMState for '${vm_name}'" >&2
    exit 1
}

resolve_output_dir() {
    local ws_real="$1"
    local vm_name="$2"
    local path
    for path in \
        "${ws_real}/tests" \
        "${ws_real}/tests/vm" \
        "${ws_real}/tests/vm/${vm_name}"
    do
        if [[ -L "$path" ]]; then
            echo "ERROR: refusing to traverse symlink '${path}'" >&2
            exit 1
        fi
    done

    local out_dir="${ws_real}/tests/vm/${vm_name}"
    mkdir -p "$out_dir"

    local out_real
    out_real="$(realpath -e "$out_dir")"
    if [[ "$out_real" != "${ws_real}/tests/vm/${vm_name}" ]]; then
        echo "ERROR: output directory '${out_real}' escapes workspace" >&2
        exit 1
    fi
    printf '%s\n' "$out_real"
}

validate_roles() {
    local ws_real="$1"
    shift
    if [[ $# -eq 0 ]]; then
        return 0
    fi

    local roles_dir="${ws_real}/roles"
    if [[ -L "$roles_dir" ]]; then
        echo "ERROR: refusing to traverse symlink '${roles_dir}'" >&2
        exit 1
    fi

    local role role_path role_real
    for role in "$@"; do
        if [[ ! "$role" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]]; then
            echo "ERROR: invalid role name '${role}'" >&2
            exit 1
        fi
        role_path="${roles_dir}/${role}"
        if [[ -L "$role_path" ]]; then
            echo "ERROR: refusing to traverse symlink for role '${role}'" >&2
            exit 1
        fi
        if [[ ! -d "$role_path" ]]; then
            echo "ERROR: role '${role}' not found in ${roles_dir}" >&2
            exit 1
        fi
        role_real="$(realpath -e "$role_path")"
        if [[ "$role_real" != "${roles_dir}/${role}" ]]; then
            echo "ERROR: role path '${role_real}' escapes workspace" >&2
            exit 1
        fi
    done
}

create_pw_file() {
    local pw_file
    pw_file="$(mktemp)"
    chmod 600 "$pw_file"
    printf '%s' "$VM_GUEST_PASS" > "$pw_file"
    printf '%s\n' "$pw_file"
}
