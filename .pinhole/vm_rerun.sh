#!/usr/bin/env bash
set -euo pipefail

readonly VM_NAME="${VM_NAME:-test-workstation-kubuntu}"
readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"
readonly VM_GUEST_USER="zptest"
readonly VM_GUEST_PASS="test"
readonly GUEST_RERUN_SCRIPT="/mnt/workstation-kubuntu/tests/vm_rerun"

ROLES=()
CHECK_DIFF=false
PW_FILE=""

cleanup() {
    if [[ -n "$PW_FILE" && -f "$PW_FILE" ]]; then
        rm -f -- "$PW_FILE"
    fi
}
trap cleanup EXIT

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --role)
                if [[ $# -lt 2 ]]; then
                    echo "ERROR: --role requires a value" >&2
                    exit 1
                fi
                ROLES+=("$2")
                shift 2
                ;;
            --role=*)
                ROLES+=("${1#--role=}")
                shift
                ;;
            --check-diff|--check-diff=true)
                CHECK_DIFF=true
                shift
                ;;
            --no-check-diff|--check-diff=false)
                CHECK_DIFF=false
                shift
                ;;
            *)
                echo "ERROR: unknown argument '$1'" >&2
                exit 1
                ;;
        esac
    done
}

validate_roles() {
    local ws_real="$1"
    if [[ ${#ROLES[@]} -eq 0 ]]; then
        return 0
    fi

    local roles_dir="${ws_real}/roles"
    if [[ -L "$roles_dir" ]]; then
        echo "ERROR: refusing to traverse symlink '${roles_dir}'" >&2
        exit 1
    fi

    local role role_path role_real
    for role in "${ROLES[@]}"; do
        if [[ ! "$role" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]]; then
            echo "ERROR: invalid role name '$role'" >&2
            exit 1
        fi
        role_path="${roles_dir}/${role}"
        if [[ -L "$role_path" ]]; then
            echo "ERROR: refusing to traverse symlink for role '$role'" >&2
            exit 1
        fi
        if [[ ! -d "$role_path" ]]; then
            echo "ERROR: role '$role' not found in ${roles_dir}" >&2
            exit 1
        fi
        role_real="$(realpath -e "$role_path")"
        if [[ "$role_real" != "${roles_dir}/${role}" ]]; then
            echo "ERROR: role path '$role_real' escapes workspace" >&2
            exit 1
        fi
    done
}

get_vm_state() {
    local info line
    if ! info="$(VBoxManage showvminfo "$VM_NAME" --machinereadable 2>/dev/null)"; then
        echo "ERROR: VM '$VM_NAME' is not registered in VirtualBox" >&2
        exit 1
    fi
    while IFS= read -r line; do
        if [[ "$line" == VMState=\"*\" ]]; then
            line="${line#VMState=\"}"
            printf '%s\n' "${line%\"}"
            return 0
        fi
    done <<< "$info"
    echo "ERROR: could not determine VMState for '$VM_NAME'" >&2
    exit 1
}

reset_rerun_output() {
    local ws_real="$1"
    local path
    for path in "${ws_real}/tests" "${ws_real}/tests/vm" "${ws_real}/tests/vm/output"; do
        if [[ -L "$path" ]]; then
            echo "ERROR: refusing to traverse symlink '$path'" >&2
            exit 1
        fi
    done

    local out_dir="${ws_real}/tests/vm/output"
    mkdir -p "$out_dir"

    local out_real
    out_real="$(realpath -e "$out_dir")"
    if [[ "$out_real" != "${ws_real}/tests/vm/output" ]]; then
        echo "ERROR: output directory '$out_real' escapes workspace" >&2
        exit 1
    fi

    rm -f -- \
        "${out_real}/rerun.log" \
        "${out_real}/rerun.err" \
        "${out_real}/rerun.exit"
}

main() {
    parse_args "$@"

    if ! command -v VBoxManage >/dev/null 2>&1; then
        echo "ERROR: VBoxManage not found in PATH" >&2
        exit 1
    fi

    local ws_real
    ws_real="$(realpath -e "$WORKSPACE")"
    validate_roles "$ws_real"

    local state
    state="$(get_vm_state)"
    if [[ "$state" != "running" ]]; then
        echo "ERROR: VM '$VM_NAME' is not running (state=${state}); start it with vm_start or vm_start_full_test" >&2
        exit 1
    fi

    reset_rerun_output "$ws_real"

    PW_FILE="$(mktemp)"
    chmod 600 "$PW_FILE"
    printf '%s' "$VM_GUEST_PASS" > "$PW_FILE"

    local guest_args=("$GUEST_RERUN_SCRIPT")
    if [[ "$CHECK_DIFF" == true ]]; then
        guest_args+=("--check-diff")
    fi
    if [[ ${#ROLES[@]} -gt 0 ]]; then
        guest_args+=("--" "${ROLES[@]}")
    fi

    VBoxManage --nologo guestcontrol "$VM_NAME" start \
        --exe /usr/bin/bash \
        --username "$VM_GUEST_USER" \
        --passwordfile "$PW_FILE" \
        -- "${guest_args[@]}"

    local roles_summary="all"
    if [[ ${#ROLES[@]} -gt 0 ]]; then
        roles_summary="${ROLES[*]}"
    fi
    echo "Started rerun in VM '${VM_NAME}' (check_diff=${CHECK_DIFF}, roles=${roles_summary}). Monitor tests/vm/output/rerun.log and rerun.exit."
}

main "$@"
