#!/usr/bin/env bash
set -euo pipefail

readonly VM_NAME="${VM_NAME:-test-workstation-kubuntu}"

if ! command -v VBoxManage >/dev/null 2>&1; then
    echo "ERROR: VBoxManage not found in PATH" >&2
    exit 1
fi

if ! info="$(VBoxManage showvminfo "$VM_NAME" --machinereadable 2>/dev/null)"; then
    echo "ERROR: VM '$VM_NAME' is not registered in VirtualBox" >&2
    exit 1
fi

state=""
while IFS= read -r line; do
    if [[ "$line" == VMState=\"*\" ]]; then
        state="${line#VMState=\"}"
        state="${state%\"}"
        break
    fi
done <<< "$info"

case "$state" in
    poweroff|aborted|saved)
        echo "VM '${VM_NAME}' is already stopped (state=${state})."
        exit 0
        ;;
    "")
        echo "ERROR: could not determine VMState for '$VM_NAME'" >&2
        exit 1
        ;;
esac

VBoxManage controlvm "$VM_NAME" poweroff
echo "Powered off VM '${VM_NAME}'."
