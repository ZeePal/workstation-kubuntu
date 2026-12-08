#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"
readonly GUEST_TEST_SCRIPT="/mnt/workstation-kubuntu/tests/vm_test"

VERSION="$DEFAULT_VM_VERSION"
ROLES=()
ASYNC=false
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
            --version)
                [[ $# -ge 2 ]] || { echo "ERROR: --version requires a value" >&2; exit 1; }
                VERSION="$2"
                shift 2
                ;;
            --version=*)
                VERSION="${1#--version=}"
                shift
                ;;
            --role)
                [[ $# -ge 2 ]] || { echo "ERROR: --role requires a value" >&2; exit 1; }
                ROLES+=("$2")
                shift 2
                ;;
            --role=*)
                ROLES+=("${1#--role=}")
                shift
                ;;
            --async|--async=true)
                ASYNC=true
                shift
                ;;
            --no-async|--async=false)
                ASYNC=false
                shift
                ;;
            *)
                echo "ERROR: unknown argument '$1'" >&2
                exit 1
                ;;
        esac
    done
}

main() {
    parse_args "$@"
    require_vboxmanage

    local vm_name ws_real out_real state
    vm_name="$(resolve_vm_name "$VERSION")"
    ws_real="$(realpath -e "$WORKSPACE")"
    if [[ ${#ROLES[@]} -gt 0 ]]; then
        validate_roles "$ws_real" "${ROLES[@]}"
    fi

    state="$(get_vm_state "$vm_name")"
    if [[ "$state" != "running" ]]; then
        echo "ERROR: VM '${vm_name}' is not running (state=${state}); start it with vm_start or vm_start_full_install" >&2
        exit 1
    fi

    out_real="$(resolve_output_dir "$ws_real" "$vm_name")"
    rm -f -- "${out_real}/test.log" "${out_real}/test.exit"

    PW_FILE="$(create_pw_file)"

    local guest_args=("$GUEST_TEST_SCRIPT")
    if [[ "$ASYNC" == true ]]; then
        guest_args+=("--log-only")
    fi
    if [[ ${#ROLES[@]} -gt 0 ]]; then
        guest_args+=("--" "${ROLES[@]}")
    fi

    if [[ "$ASYNC" == true ]]; then
        VBoxManage --nologo guestcontrol "$vm_name" start \
            --exe /usr/bin/bash \
            --username "$VM_GUEST_USER" \
            --passwordfile "$PW_FILE" \
            -- "${guest_args[@]}"

        local roles_summary="all"
        if [[ ${#ROLES[@]} -gt 0 ]]; then
            roles_summary="${ROLES[*]}"
        fi
        echo "Started tests in VM '${vm_name}' (roles=${roles_summary}). Monitor tests/vm/${vm_name}/test.log and test.exit."
        return 0
    fi

    VBoxManage --nologo guestcontrol "$vm_name" run \
        --exe /usr/bin/bash \
        --username "$VM_GUEST_USER" \
        --passwordfile "$PW_FILE" \
        --wait-stdout \
        --wait-stderr \
        -- "${guest_args[@]}"
}

main "$@"
