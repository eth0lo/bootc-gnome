#!/usr/bin/env bash
# Shared host-side VM mechanics. Sourcing this file has no side effects.

# Arguments: required executable names. Return 1 with an actionable error if
# any is missing; otherwise return 0. Does not install anything on the host.
vm_require_tools() {
    local tool
    for tool in "$@"; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            printf 'Required host tool not found: %s. Install it and retry.\n' "$tool" >&2
            return 1
        fi
    done
}

# No arguments. Return 1 if this host user cannot access hardware acceleration.
vm_require_kvm() {
    if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
        printf 'KVM is unavailable to this user. Check access to /dev/kvm.\n' >&2
        return 1
    fi
}

# Arguments: PID and QEMU VM name. Return 0 only for a live matching process.
# A saved PID can outlive its VM and be reused by an unrelated process.
vm_process_matches() {
    local pid="$1"
    local vm_name="$2"
    local process_args

    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    process_args="$(ps -p "$pid" -o args= 2>/dev/null)" || return 1
    # QEMU may print additional name attributes after a comma. Require a name
    # boundary so bootc-builder-old does not match bootc-builder.
    [[ "$process_args" == *qemu-system-x86_64* ]] || return 1
    [[ " $process_args " == *" -name $vm_name "* ||
        " $process_args " == *" -name $vm_name,"* ]]
}

# Arguments: PID-file path and VM name. Return 0 if that VM is running.
# This is intentionally read-only: checking an existing VM must not lose the
# PID file that the stop script will need later.
vm_is_running() {
    local pid_file="$1"
    local vm_name="$2"
    [[ -f "$pid_file" ]] || return 1
    vm_process_matches "$(<"$pid_file")" "$vm_name"
}

# Arguments: PID-file path and VM name. Print true/false for the caller's
# vm_running flag. Remove only stale PID files; preserve valid running state.
vm_reconcile_pid_file() {
    local pid_file="$1"
    local vm_name="$2"
    if vm_is_running "$pid_file" "$vm_name"; then
        printf 'true\n'
    else
        if ! rm -f "$pid_file"; then
            printf 'Could not remove stale PID file: %s. Check its directory permissions.\n' "$pid_file" >&2
            return 1
        fi
        printf 'false\n'
    fi
}

# Optional argument: firmware search root (empty for the host filesystem).
# Print CODE|VARS paths on success; return 1 if no readable matching pair exists.
# Distributions install OVMF (the VM's UEFI firmware) in different locations.
# CODE and VARS must come from the same firmware variant, including its size.
vm_find_firmware() {
    local search_root="${1:-}"
    local firmware_pair firmware_code firmware_vars
    local firmware_pairs=(
        '/usr/share/edk2/ovmf/OVMF_CODE.fd|/usr/share/edk2/ovmf/OVMF_VARS.fd'
        '/usr/share/edk2/ovmf/OVMF_CODE_4M.fd|/usr/share/edk2/ovmf/OVMF_VARS_4M.fd'
        '/usr/share/OVMF/OVMF_CODE.fd|/usr/share/OVMF/OVMF_VARS.fd'
        '/usr/share/OVMF/OVMF_CODE_4M.fd|/usr/share/OVMF/OVMF_VARS_4M.fd'
    )

    for firmware_pair in "${firmware_pairs[@]}"; do
        firmware_code="$search_root${firmware_pair%%|*}"
        firmware_vars="$search_root${firmware_pair#*|}"
        if [[ -r "$firmware_code" && -r "$firmware_vars" ]]; then
            printf '%s|%s\n' "$firmware_code" "$firmware_vars"
            return 0
        fi
    done
    printf 'Could not locate an OVMF CODE/VARS pair. Install OVMF firmware.\n' >&2
    return 1
}

# Arguments: PID, VM name, timeout in seconds. Return 0 once the matching VM
# has exited, or 1 on timeout. Recheck identity in case Linux reuses the PID.
vm_wait_for_exit() {
    local pid="$1"
    local vm_name="$2"
    local timeout_seconds="$3"
    local elapsed_seconds

    for ((elapsed_seconds = 0; elapsed_seconds < timeout_seconds; elapsed_seconds++)); do
        if ! vm_process_matches "$pid" "$vm_name"; then
            return 0
        fi
        sleep 1
    done
    ! vm_process_matches "$pid" "$vm_name"
}

# Arguments: PID-file path, VM name, graceful timeout, SIGTERM timeout (seconds).
# Call after requesting guest shutdown over SSH. Remove the PID file only once
# the VM is gone. Return 1 and retain it if QEMU survives SIGTERM, so a later
# stop can retry. We do not silently force-kill a VM writing its disk.
vm_finish_shutdown() {
    local pid_file="$1"
    local vm_name="$2"
    local shutdown_timeout_seconds="$3"
    local terminate_timeout_seconds="$4"
    local pid
    pid="$(<"$pid_file")"

    if ! vm_wait_for_exit "$pid" "$vm_name" "$shutdown_timeout_seconds"; then
        printf 'Guest did not power off in time; sending QEMU SIGTERM.\n' >&2
        # The process may have exited between the wait and this check.
        if vm_process_matches "$pid" "$vm_name"; then
            if ! kill "$pid" 2>/dev/null && vm_process_matches "$pid" "$vm_name"; then
                printf 'Could not stop QEMU process %s. PID file retained: %s\n' "$pid" "$pid_file" >&2
                return 1
            fi
        fi
        if ! vm_wait_for_exit "$pid" "$vm_name" "$terminate_timeout_seconds"; then
            printf 'QEMU process %s is still running. Inspect the VM logs and retry stop.\n' "$pid" >&2
            return 1
        fi
    fi
    rm -f "$pid_file"
}
