#!/usr/bin/env bash
# Start the prepared builder VM and wait until its setup is finished.
# The VM runs in the background; SSH is forwarded only on host localhost.
# This script checks that guest sudo and Podman are ready to use.
#
# Run ./builder/prepare.sh once first, then run:
#   ./builder/start.sh
#
# Optional settings: BUILDER_SSH_PORT (default 2222), BUILDER_MEMORY_MB
# (default 8192), and BUILDER_CPUS (default 4).
# Requires QEMU/KVM, OVMF firmware, SSH tools, and timeout on the host.
# Runs as your normal user; it does not use host sudo.
# Reuses the VM disk and saves logs/PID under output/builder/runtime/.
set -euo pipefail
umask 077

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
builder_dir="$repo_root/output/builder"
runtime_dir="$builder_dir/runtime"
disk="$builder_dir/disk.qcow2"
seed="$builder_dir/cloud-init.iso"
ssh_port="${BUILDER_SSH_PORT:-2222}"
memory_mb="${BUILDER_MEMORY_MB:-8192}"
cpus="${BUILDER_CPUS:-4}"
known_hosts="$runtime_dir/known_hosts"

if [[ ! -f "$disk" || ! -f "$seed" ]]; then
    printf 'Builder disk or cloud-init seed is missing; run ./builder/prepare.sh first.\n' >&2
    exit 1
fi
vm_require_kvm
vm_require_tools qemu-system-x86_64 ssh timeout nohup ps

mkdir -p "$runtime_dir"
vm_running="$(vm_reconcile_pid_file "$runtime_dir/qemu.pid" bootc-builder)"
if [[ "$vm_running" == true ]]; then
    old_pid="$(<"$runtime_dir/qemu.pid")"
    running_args="$(ps -p "$old_pid" -o args=)"
    if [[ "$running_args" != *"hostfwd=tcp:127.0.0.1:${ssh_port}-:22"* ]]; then
        printf 'Builder VM is already running with a different SSH port. Stop it before changing BUILDER_SSH_PORT.\n' >&2
        exit 1
    fi
    printf 'Builder VM is already running (PID %s). Checking readiness.\n' "$old_pid"
fi
if [[ ! -f "$runtime_dir/id_ed25519" ]]; then
    printf 'Builder SSH key is missing; rerun ./builder/prepare.sh.\n' >&2
    exit 1
fi

if [[ "$vm_running" != true ]]; then
    if (: >/dev/tcp/127.0.0.1/"$ssh_port") 2>/dev/null; then
        printf 'Host TCP port %s is already in use. Set BUILDER_SSH_PORT to another port.\n' "$ssh_port" >&2
        exit 1
    fi

    firmware_pair="$(vm_find_firmware)"
    firmware_code="${firmware_pair%%|*}"
    firmware_vars="${firmware_pair#*|}"
    # UEFI settings change as the VM runs. Keep this VM's writable settings
    # separate from the system-provided, read-only firmware templates.
    if [[ ! -f "$runtime_dir/OVMF_VARS.fd" ]]; then
        cp "$firmware_vars" "$runtime_dir/OVMF_VARS.fd"
    fi

    # KVM accelerates this VM; host CPU features are exposed to the guest.
    # User-mode networking needs no host network setup or sudo. The loopback
    # forward makes SSH reachable locally without exposing it to the network.
    nohup qemu-system-x86_64 \
        -name bootc-builder \
        -machine q35,accel=kvm \
        -cpu host \
        -smp "$cpus" \
        -m "$memory_mb" \
        -drive if=pflash,format=raw,readonly=on,file="$firmware_code" \
        -drive if=pflash,format=raw,file="$runtime_dir/OVMF_VARS.fd" \
        -drive if=virtio,format=qcow2,file="$disk" \
        -drive media=cdrom,readonly=on,file="$seed" \
        -netdev user,id=net0,hostfwd="tcp:127.0.0.1:${ssh_port}-:22" \
        -device virtio-net-pci,netdev=net0 \
        -display none \
        -serial "file:$runtime_dir/serial.log" \
        >"$runtime_dir/qemu.log" 2>&1 </dev/null &
    qemu_pid=$!
    printf '%s\n' "$qemu_pid" >"$runtime_dir/qemu.pid"
    sleep 1
    if ! kill -0 "$qemu_pid" 2>/dev/null; then
        rm -f "$runtime_dir/qemu.pid"
        printf 'QEMU failed to start:\n' >&2
        cat "$runtime_dir/qemu.log" >&2
        exit 1
    fi
fi

printf 'Ensuring Fedora builder VM is ready; checking SSH on port %s...\n' "$ssh_port"
# BatchMode prevents password prompts from hanging automation. A separate
# known-hosts file tracks only this VM, without changing the user's SSH setup.
ssh_args=(
    -i "$runtime_dir/id_ed25519"
    -p "$ssh_port"
    -o BatchMode=yes
    -o ConnectTimeout=3
    -o StrictHostKeyChecking=accept-new
    -o "UserKnownHostsFile=$known_hosts"
    -o ServerAliveInterval=15
    -o ServerAliveCountMax=3
)
connected=false
for ((attempt = 1; attempt <= 180; attempt++)); do
    if ssh "${ssh_args[@]}" builder@127.0.0.1 true 2>/dev/null; then
        connected=true
        break
    fi
    if ! vm_is_running "$runtime_dir/qemu.pid" bootc-builder; then
        printf 'Builder VM exited before SSH was ready. Inspect %s/qemu.log\n' "$runtime_dir" >&2
        exit 1
    fi
    sleep 5
done
if [[ "$connected" != true ]]; then
    printf 'Builder SSH did not become ready. Inspect %s/serial.log\n' "$runtime_dir" >&2
    exit 1
fi

printf 'SSH is ready; waiting for cloud-init package provisioning to finish...\n'
# SSH can accept connections before first-boot package installation finishes.
# Wait for provisioning, then check the tools and disk capacity builds need.
if ! timeout 1800s ssh "${ssh_args[@]}" builder@127.0.0.1 'cloud-init status --wait'; then
    printf 'Builder provisioning failed or timed out. Inspect %s/serial.log and cloud-init logs in the guest.\n' "$runtime_dir" >&2
    exit 1
fi
# This source is interpreted by Bash in the guest, not by the host shell.
if ! timeout 60s ssh "${ssh_args[@]}" builder@127.0.0.1 'bash -s' \
    <"$repo_root/builder/guest/check-ready.sh"; then
    printf 'Builder tools or disk capacity are not ready. Inspect the guest and %s/serial.log\n' "$runtime_dir" >&2
    exit 1
fi
printf 'Builder VM is ready. Connect with ./builder/shell.sh\n'
