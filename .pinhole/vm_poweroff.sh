#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

VERSION="$DEFAULT_VM_VERSION"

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

    local vm_name state
    vm_name="$(resolve_vm_name "$VERSION")"
    state="$(get_vm_state "$vm_name")"

    case "$state" in
        poweroff|aborted|saved)
            echo "VM '${vm_name}' is already stopped (state=${state})."
            exit 0
            ;;
    esac

    VBoxManage controlvm "$vm_name" poweroff
    echo "Powered off VM '${vm_name}'."
}

main "$@"
