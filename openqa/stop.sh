#!/usr/bin/env bash
# Shut down the dedicated openQA VM without deleting its disk or credentials.
# Run from any folder: ./openqa/stop.sh
# Requires SSH, timeout, and ps on the host; no host sudo is used.
# Set OPENQA_SSH_PORT if the VM uses a non-default SSH port (default 2244).
# A failed shutdown retains the PID file so a later stop can retry.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
runtime_dir="$repo_root/output/openqa/runtime"
pid_file="$runtime_dir/qemu.pid"
ssh_port="${OPENQA_SSH_PORT:-2244}"

vm_require_tools ssh timeout ps
vm_running="$(vm_reconcile_pid_file "$pid_file" bootc-openqa)"
if [[ "$vm_running" != true ]]; then
    printf 'openQA VM is not running; any stale PID file was removed.\n'
    exit 0
fi

# Let the guest flush writes and stop its services before terminating QEMU.
# SSH may disconnect during poweroff; the process wait is the final check.
ssh_args=(
    -i "$runtime_dir/id_ed25519"
    -p "$ssh_port"
    -o BatchMode=yes
    -o ConnectTimeout=5
    -o StrictHostKeyChecking=accept-new
    -o "UserKnownHostsFile=$runtime_dir/known_hosts"
)
if ! timeout 15s ssh "${ssh_args[@]}" openqa@127.0.0.1 'sudo -n systemctl poweroff'; then
    printf 'Guest shutdown request did not complete; checking whether QEMU exits.\n' >&2
fi
vm_finish_shutdown "$pid_file" bootc-openqa 60 15
printf 'openQA VM stopped. Its disk and credentials are preserved.\n'
