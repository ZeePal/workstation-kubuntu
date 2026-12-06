#!/usr/bin/env bash
set -euo pipefail

readonly VM_NAME="${VM_NAME:-test-workstation-kubuntu}"
readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"
readonly SNAPSHOT_NAME="post-build"

HEADLESS=false

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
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

require_snapshot() {
    local snapshots
    snapshots="$(VBoxManage snapshot "$VM_NAME" list --machinereadable 2>/dev/null || true)"
    if [[ "$snapshots" != *"=\"${SNAPSHOT_NAME}\""* ]]; then
        echo "ERROR: snapshot '$SNAPSHOT_NAME' not found on VM '$VM_NAME'" >&2
        exit 1
    fi
}

reset_output_dir() {
    local ws_real path
    ws_real="$(realpath -e "$WORKSPACE")"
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
        "${out_real}/bootstrap_install.log" \
        "${out_real}/bootstrap_install.err" \
        "${out_real}/bootstrap_install.timings" \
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

    local state
    state="$(get_vm_state)"
    require_snapshot

    case "$state" in
        poweroff|aborted|saved)
            ;;
        *)
            echo "Powering off VM '$VM_NAME' (state=$state)..."
            VBoxManage controlvm "$VM_NAME" poweroff
            ;;
    esac

    reset_output_dir

    echo "Restoring snapshot '$SNAPSHOT_NAME' on VM '$VM_NAME'..."
    VBoxManage snapshot "$VM_NAME" restore "$SNAPSHOT_NAME"

    if [[ "$HEADLESS" == true ]]; then
        echo "Starting VM '$VM_NAME' (headless=true)..."
        VBoxManage startvm "$VM_NAME" --type headless
    else
        echo "Starting VM '$VM_NAME' (headless=false)..."
        VBoxManage startvm "$VM_NAME"
    fi
}

main "$@"
