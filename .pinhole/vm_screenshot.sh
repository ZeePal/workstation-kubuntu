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

    local ws_real vm_name state output_dir out_file
    ws_real="$(realpath -e "${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}")"
    vm_name="$(resolve_vm_name "$VERSION")"
    state="$(get_vm_state "$vm_name")"

    if [[ "$state" != "running" && "$state" != "paused" ]]; then
        echo "ERROR: VM '${vm_name}' is not running (state=${state})." >&2
        exit 1
    fi

    output_dir="$(resolve_output_dir "$ws_real" "$vm_name")"
    out_file="${output_dir}/screenshot.$(date +%Y%m%d-%H%M%S)-$$.png"

    VBoxManage controlvm "$vm_name" screenshotpng "$out_file"
    echo "$out_file"
}

main "$@"
