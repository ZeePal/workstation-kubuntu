#!/usr/bin/env bash
set -euo pipefail

readonly VM_NAME="${VM_NAME:-test-workstation-kubuntu}"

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

main() {
    parse_args "$@"

    if ! command -v VBoxManage >/dev/null 2>&1; then
        echo "ERROR: VBoxManage not found in PATH" >&2
        exit 1
    fi

    local state
    state="$(get_vm_state)"

    case "$state" in
        running)
            echo "VM '${VM_NAME}' is already running."
            exit 0
            ;;
        poweroff|aborted|saved)
            ;;
        *)
            echo "ERROR: VM '${VM_NAME}' cannot be started from state '${state}'" >&2
            exit 1
            ;;
    esac

    if [[ "$HEADLESS" == true ]]; then
        echo "Starting VM '${VM_NAME}' without snapshot restore (headless=true)..."
        VBoxManage startvm "$VM_NAME" --type headless
    else
        echo "Starting VM '${VM_NAME}' without snapshot restore (headless=false)..."
        VBoxManage startvm "$VM_NAME"
    fi
}

main "$@"
