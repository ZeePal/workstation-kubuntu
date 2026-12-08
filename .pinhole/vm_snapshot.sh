#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "${SCRIPT_DIR}/_common.sh"

readonly WORKSPACE="${ZP_PINHOLE_WORKSPACE:?ZP_PINHOLE_WORKSPACE must be set}"

VERSION="$DEFAULT_VM_VERSION"
ACTION=""
SLOT="post-install"
DESCRIPTION=""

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
            --action)
                [[ $# -ge 2 ]] || { echo "ERROR: --action requires a value" >&2; exit 1; }
                ACTION="$2"
                shift 2
                ;;
            --action=*)
                ACTION="${1#--action=}"
                shift
                ;;
            --slot)
                [[ $# -ge 2 ]] || { echo "ERROR: --slot requires a value" >&2; exit 1; }
                SLOT="$2"
                shift 2
                ;;
            --slot=*)
                SLOT="${1#--slot=}"
                shift
                ;;
            --description)
                [[ $# -ge 2 ]] || { echo "ERROR: --description requires a value" >&2; exit 1; }
                DESCRIPTION="$2"
                shift 2
                ;;
            --description=*)
                DESCRIPTION="${1#--description=}"
                shift
                ;;
            *)
                echo "ERROR: unknown argument '$1'" >&2
                exit 1
                ;;
        esac
    done
    if [[ -z "$ACTION" ]]; then
        echo "ERROR: --action is required (take|restore|delete|list)" >&2
        exit 1
    fi
    case "$SLOT" in
        post-install|post-install-dev) ;;
        *)
            echo "ERROR: invalid --slot '${SLOT}' (allowed: post-install, post-install-dev)" >&2
            exit 1
            ;;
    esac
}

has_snapshot() {
    local vm_name="$1"
    local snap="$2"
    VBoxManage snapshot "$vm_name" list --machinereadable 2>/dev/null \
        | grep -Fxq "SnapshotName=\"${snap}\"" \
        || VBoxManage snapshot "$vm_name" list --machinereadable 2>/dev/null \
        | grep -Eq "^SnapshotName-[0-9-]+=\"${snap}\"$"
}

require_poweroff() {
    local vm_name="$1"
    local state
    state="$(get_vm_state "$vm_name")"
    case "$state" in
        poweroff|aborted) return 0 ;;
        *)
            echo "ERROR: VM '${vm_name}' must be powered off (state=${state}); run vm_poweroff first." >&2
            exit 1
            ;;
    esac
}

build_description() {
    local ws_real ts sha repo_state prefix
    ws_real="$(realpath -e "$WORKSPACE")"
    ts="$(date -Iseconds)"
    sha="$(git -C "$ws_real" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    if [[ -z "$(git -C "$ws_real" status --porcelain 2>/dev/null)" ]]; then
        repo_state="clean"
    else
        repo_state="dirty"
    fi
    prefix="${ts} sha=${sha} repo=${repo_state}"
    if [[ -n "$DESCRIPTION" ]]; then
        printf '%s | %s\n' "$prefix" "$DESCRIPTION"
    else
        printf '%s\n' "$prefix"
    fi
}

main() {
    parse_args "$@"
    require_vboxmanage

    local vm_name desc
    vm_name="$(resolve_vm_name "$VERSION")"

    case "$ACTION" in
        list)
            VBoxManage snapshot "$vm_name" list --details
            ;;
        take)
            require_poweroff "$vm_name"
            desc="$(build_description)"
            if has_snapshot "$vm_name" "$SLOT"; then
                VBoxManage snapshot "$vm_name" delete "$SLOT"
            fi
            VBoxManage snapshot "$vm_name" take "$SLOT" --description "$desc"
            echo "Saved snapshot '${SLOT}' for VM '${vm_name}' (${desc})."
            ;;
        restore)
            require_poweroff "$vm_name"
            if ! has_snapshot "$vm_name" "$SLOT"; then
                echo "ERROR: snapshot '${SLOT}' not found on VM '${vm_name}'." >&2
                exit 1
            fi
            VBoxManage snapshot "$vm_name" restore "$SLOT"
            echo "Restored snapshot '${SLOT}' for VM '${vm_name}'."
            ;;
        delete)
            if ! has_snapshot "$vm_name" "$SLOT"; then
                echo "Snapshot '${SLOT}' does not exist on VM '${vm_name}'."
                exit 0
            fi
            VBoxManage snapshot "$vm_name" delete "$SLOT"
            echo "Deleted snapshot '${SLOT}' for VM '${vm_name}'."
            ;;
        *)
            echo "ERROR: invalid action '${ACTION}' (expected: take|restore|delete|list)" >&2
            exit 1
            ;;
    esac
}

main "$@"
