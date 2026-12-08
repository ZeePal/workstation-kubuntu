#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"
readonly SNAPSHOT_NAME="post-build"

VERSION="$DEFAULT_VM_VERSION"
HEADLESS=false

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
            --headless|--headless=true)
                HEADLESS=true
                shift
                ;;
            --no-headless|--headless=false)
                HEADLESS=false
                shift
                ;;
            *)
                echo "ERROR: unknown argument '$1'" >&2
                exit 1
                ;;
        esac
    done
}

require_snapshot() {
    local vm_name="$1"
    local snapshots
    snapshots="$(VBoxManage snapshot "$vm_name" list --machinereadable 2>/dev/null || true)"
    if [[ "$snapshots" != *"=\"${SNAPSHOT_NAME}\""* ]]; then
        echo "ERROR: snapshot '${SNAPSHOT_NAME}' not found on VM '${vm_name}'" >&2
        exit 1
    fi
}

main() {
    parse_args "$@"
    require_vboxmanage

    local vm_name ws_real out_real state
    vm_name="$(resolve_vm_name "$VERSION")"
    ws_real="$(realpath -e "$WORKSPACE")"
    state="$(get_vm_state "$vm_name")"
    require_snapshot "$vm_name"

    case "$state" in
        poweroff|aborted|saved)
            ;;
        *)
            echo "Powering off VM '${vm_name}' (state=${state})..."
            VBoxManage controlvm "$vm_name" poweroff
            ;;
    esac

    out_real="$(resolve_output_dir "$ws_real" "$vm_name")"
    rm -f -- \
        "${out_real}/bootstrap_install.log" \
        "${out_real}/bootstrap_install.err" \
        "${out_real}/bootstrap_install.timings" \
        "${out_real}/rerun.log" \
        "${out_real}/rerun.err" \
        "${out_real}/rerun.exit" \
        "${out_real}/test.log" \
        "${out_real}/test.exit"

    echo "Restoring snapshot '${SNAPSHOT_NAME}' on VM '${vm_name}'..."
    VBoxManage snapshot "$vm_name" restore "$SNAPSHOT_NAME"

    if [[ "$HEADLESS" == true ]]; then
        echo "Starting VM '${vm_name}' (headless=true)..."
        VBoxManage startvm "$vm_name" --type headless
    else
        echo "Starting VM '${vm_name}' (headless=false)..."
        VBoxManage startvm "$vm_name"
    fi
}

main "$@"
