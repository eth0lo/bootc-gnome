#!/usr/bin/env bash
# Start the prepared openQA VM and wait for provisioning and the web service.
# Run from any folder: ./openqa/start.sh
# Requires QEMU/KVM, OVMF firmware, SSH, curl, timeout, nohup, and ps on the host.
# Run ./openqa/prepare.sh first. The VM stays in the background with logs and its
# PID under output/openqa/runtime/. Calling start again checks the existing VM.
# Settings: OPENQA_SSH_PORT (2244), OPENQA_WEB_PORT (1080), OPENQA_CPUS (6),
# and OPENQA_MEMORY_MB (12288). Both forwarded ports bind to host loopback.
set -euo pipefail
umask 077

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
vm_dir="$repo_root/output/openqa"
runtime_dir="$vm_dir/runtime"
disk="$vm_dir/disk.qcow2"
seed="$vm_dir/cloud-init.iso"
ssh_port="${OPENQA_SSH_PORT:-2244}"
web_port="${OPENQA_WEB_PORT:-1080}"
cpus="${OPENQA_CPUS:-6}"
memory_mb="${OPENQA_MEMORY_MB:-12288}"

if [[ ! -f "$disk" || ! -f "$seed" || ! -f "$runtime_dir/id_ed25519" ]]; then
    printf 'openQA disk, seed, or SSH key is missing. Run ./openqa/prepare.sh first.\n' >&2
    exit 1
fi
vm_require_kvm
vm_require_tools qemu-system-x86_64 ssh curl timeout nohup ps

vm_running="$(vm_reconcile_pid_file "$runtime_dir/qemu.pid" bootc-openqa)"
if [[ "$vm_running" == true ]]; then
    old_pid="$(<"$runtime_dir/qemu.pid")"
    running_args="$(ps -p "$old_pid" -o args=)"
    if [[ "$running_args" != *"hostfwd=tcp:127.0.0.1:${ssh_port}-:22"* ||
        "$running_args" != *"hostfwd=tcp:127.0.0.1:${web_port}-:1080"* ]]; then
        printf 'openQA VM is running with different forwarded ports. Stop it before changing OPENQA_SSH_PORT or OPENQA_WEB_PORT.\n' >&2
        exit 1
    fi
    printf 'openQA VM is already running (PID %s); checking readiness.\n' "$old_pid"
fi

if [[ "$vm_running" != true ]]; then
    for forwarded_port in "$ssh_port" "$web_port"; do
        if (: >/dev/tcp/127.0.0.1/"$forwarded_port") 2>/dev/null; then
            printf 'Host TCP port %s is already in use. Change OPENQA_SSH_PORT or OPENQA_WEB_PORT.\n' "$forwarded_port" >&2
            exit 1
        fi
    done

    firmware_pair="$(vm_find_firmware)"
    firmware_code="${firmware_pair%%|*}"
    firmware_vars="${firmware_pair#*|}"
    # UEFI settings are writable state, so each VM gets a private copy. The
    # system-provided CODE and VARS templates must remain unchanged.
    if [[ ! -f "$runtime_dir/OVMF_VARS.fd" ]]; then
        cp "$firmware_vars" "$runtime_dir/OVMF_VARS.fd"
    fi

    # KVM accelerates the outer VM; -cpu host exposes CPU virtualization
    # features needed for nested guests. Guest acceleration needs its own
    # verification: the outer VM using KVM does not establish that by itself.
    # User-mode networking avoids host network setup; loopback forwarding
    # exposes SSH and the web UI locally rather than to the surrounding network.
    nohup qemu-system-x86_64 \
        -name bootc-openqa \
        -machine q35,accel=kvm \
        -cpu host \
        -smp "$cpus" \
        -m "$memory_mb" \
        -drive if=pflash,format=raw,readonly=on,file="$firmware_code" \
        -drive if=pflash,format=raw,file="$runtime_dir/OVMF_VARS.fd" \
        -drive if=virtio,format=qcow2,file="$disk" \
        -drive media=cdrom,readonly=on,file="$seed" \
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${ssh_port}-:22,hostfwd=tcp:127.0.0.1:${web_port}-:1080" \
        -device virtio-net-pci,netdev=net0 \
        -display none \
        -serial "file:$runtime_dir/serial.log" \
        >"$runtime_dir/qemu.log" 2>&1 </dev/null &
    qemu_pid=$!
    printf '%s\n' "$qemu_pid" >"$runtime_dir/qemu.pid"
    sleep 1
    if ! kill -0 "$qemu_pid" 2>/dev/null; then
        rm -f "$runtime_dir/qemu.pid"
        printf 'QEMU failed to start. Inspect %s/qemu.log\n' "$runtime_dir" >&2
        exit 1
    fi
fi

# Disable password prompts for automation and keep this VM's SSH identity
# separate from the user's usual known-hosts file. Keepalives bound stalled SSH.
ssh_args=(
    -i "$runtime_dir/id_ed25519"
    -p "$ssh_port"
    -o BatchMode=yes
    -o ConnectTimeout=3
    -o StrictHostKeyChecking=accept-new
    -o "UserKnownHostsFile=$runtime_dir/known_hosts"
    -o ServerAliveInterval=15
    -o ServerAliveCountMax=3
)
guest_ready=false
for ((attempt = 1; attempt <= 180; attempt++)); do
    if ssh "${ssh_args[@]}" openqa@127.0.0.1 true 2>/dev/null; then
        guest_ready=true
        break
    fi
    if ! vm_is_running "$runtime_dir/qemu.pid" bootc-openqa; then
        printf 'openQA VM exited before SSH was ready. Inspect %s/qemu.log\n' "$runtime_dir" >&2
        exit 1
    fi
    sleep 5
done
if [[ "$guest_ready" != true ]]; then
    printf 'openQA SSH did not become ready. Inspect %s/serial.log\n' "$runtime_dir" >&2
    exit 1
fi

# SSH starts before cloud-init finishes installing packages. Waiting for
# cloud-init also reports provisioning failures instead of trusting a marker.
if ! timeout 1800s ssh "${ssh_args[@]}" openqa@127.0.0.1 'cloud-init status --wait'; then
    printf 'openQA provisioning failed or timed out. Inspect %s/serial.log and guest cloud-init logs.\n' "$runtime_dir" >&2
    exit 1
fi

# The container can take longer to become ready than guest provisioning.
# Device presence is a prerequisite only; this is not a guest acceleration test.
service_ready=false
for ((attempt = 1; attempt <= 360; attempt++)); do
    if curl --fail --silent --max-time 5 --output /dev/null "http://127.0.0.1:${web_port}/" &&
        ssh "${ssh_args[@]}" openqa@127.0.0.1 \
            'test -e /dev/kvm && sudo -n systemctl is-active --quiet openqa.service && sudo -n podman exec openqa test -e /dev/kvm' 2>/dev/null; then
        service_ready=true
        break
    fi
    sleep 5
done
if [[ "$service_ready" != true ]]; then
    printf 'openQA service did not become ready. Inspect the guest openqa.service journal.\n' >&2
    exit 1
fi
printf 'openQA VM is ready. UI: http://127.0.0.1:%s\n' "$web_port"
