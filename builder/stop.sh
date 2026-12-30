#!/usr/bin/env bash
# Shut down the builder VM while keeping its disk, tools, and built images.
# Run from any folder: ./builder/stop.sh
# Requires SSH, timeout, and ps on the host; no host sudo is used.
# Set BUILDER_SSH_PORT if the VM uses a non-default SSH port (default 2222).
# A failed shutdown retains the PID file so a later stop can retry.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
runtime_dir="$repo_root/output/builder/runtime"
pid_file="$runtime_dir/qemu.pid"
ssh_port="${BUILDER_SSH_PORT:-2222}"

vm_require_tools ssh timeout ps
vm_running="$(vm_reconcile_pid_file "$pid_file" bootc-builder)"
if [[ "$vm_running" != true ]]; then
    printf 'Builder VM is not running; any stale PID file was removed.\n'
    exit 0
fi

# Ask the guest OS to flush writes and power off before terminating QEMU.
# SSH can disconnect during a successful poweroff, so process exit below is
# the final check. If SSH fails, the same bounded shutdown fallback applies.
ssh_args=(
    -i "$runtime_dir/id_ed25519"
    -p "$ssh_port"
    -o BatchMode=yes
    -o ConnectTimeout=5
    -o StrictHostKeyChecking=accept-new
    -o "UserKnownHostsFile=$runtime_dir/known_hosts"
)
if ! timeout 15s ssh "${ssh_args[@]}" builder@127.0.0.1 'sudo -n systemctl poweroff'; then
    printf 'Guest shutdown request did not complete; checking whether QEMU exits.\n' >&2
fi
vm_finish_shutdown "$pid_file" bootc-builder 60 15
printf 'Builder VM stopped. Its disk and build outputs are preserved.\n'
