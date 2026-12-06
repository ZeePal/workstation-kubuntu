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

while IFS= read -r line; do
    if [[ "$line" == VMState=\"*\" ]]; then
        state="${line#VMState=\"}"
        echo "vm: ${VM_NAME} (${state%\"})"
        exit 0
    fi
done <<< "$info"

echo "ERROR: could not determine VMState for '$VM_NAME'" >&2
exit 1
