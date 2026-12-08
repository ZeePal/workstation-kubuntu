#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"
readonly GUEST_EXEC_SCRIPT="/mnt/workstation-kubuntu/tests/vm_exec"
readonly DEFAULT_TIMEOUT=60
readonly MAX_TIMEOUT=120

VERSION="$DEFAULT_VM_VERSION"
COMMAND=""
TIMEOUT="$DEFAULT_TIMEOUT"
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
            --command)
                [[ $# -ge 2 ]] || { echo "ERROR: --command requires a value" >&2; exit 1; }
                COMMAND="$2"
                shift 2
                ;;
            --command=*)
                COMMAND="${1#--command=}"
                shift
                ;;
            --timeout)
                [[ $# -ge 2 ]] || { echo "ERROR: --timeout requires a value" >&2; exit 1; }
                TIMEOUT="$2"
                shift 2
                ;;
            --timeout=*)
                TIMEOUT="${1#--timeout=}"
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

    if [[ -z "$COMMAND" ]]; then
        echo "ERROR: --command is required" >&2
        exit 1
    fi
    if [[ ! "$TIMEOUT" =~ ^[0-9]+$ ]] || (( TIMEOUT < 1 || TIMEOUT > MAX_TIMEOUT )); then
        echo "ERROR: --timeout must be an integer between 1 and ${MAX_TIMEOUT} (got '${TIMEOUT}')" >&2
        exit 1
    fi
}

main() {
    parse_args "$@"
    require_vboxmanage

    local vm_name ws_real state
    vm_name="$(resolve_vm_name "$VERSION")"
    ws_real="$(realpath -e "$WORKSPACE")"
    state="$(get_vm_state "$vm_name")"
    if [[ "$state" != "running" ]]; then
        echo "ERROR: VM '${vm_name}' is not running (state=${state}); start it with vm_start or vm_start_full_install" >&2
        exit 1
    fi

    PW_FILE="$(create_pw_file)"

    if [[ "$ASYNC" == true ]]; then
        local out_real exec_id
        out_real="$(resolve_output_dir "$ws_real" "$vm_name")"
        exec_id="$(date +%Y%m%d-%H%M%S)-$$"
        rm -f -- "${out_real}/exec.${exec_id}.log" "${out_real}/exec.${exec_id}.exit"

        VBoxManage --nologo guestcontrol "$vm_name" start \
            --exe /usr/bin/bash \
            --username "$VM_GUEST_USER" \
            --passwordfile "$PW_FILE" \
            -- "$GUEST_EXEC_SCRIPT" --async-id "$exec_id" --command "$COMMAND"

        echo "Started exec in VM '${vm_name}'. Monitor tests/vm/${vm_name}/exec.${exec_id}.log and exec.${exec_id}.exit."
        return 0
    fi

    VBoxManage --nologo guestcontrol "$vm_name" run \
        --exe /usr/bin/bash \
        --username "$VM_GUEST_USER" \
        --passwordfile "$PW_FILE" \
        --timeout $(( TIMEOUT * 1000 )) \
        --wait-stdout \
        --wait-stderr \
        -- "$GUEST_EXEC_SCRIPT" --command "$COMMAND"
}

main "$@"
