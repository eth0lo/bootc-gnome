#!/usr/bin/env bash
# Schedule the upstream openQA example job and wait for its result.
# Run after ./openqa/start.sh: ./openqa/smoke.sh
# Requires SSH and timeout on the host and a running openQA VM. Set
# OPENQA_SSH_PORT for a non-default port (default 2244).
# The guest-side script below runs the client inside the openQA container;
# its output is retained in output/openqa/runtime/smoke-job.txt.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
runtime_dir="$repo_root/output/openqa/runtime"
ssh_port="${OPENQA_SSH_PORT:-2244}"

vm_require_tools ssh timeout tee
if [[ ! -f "$runtime_dir/id_ed25519" ]]; then
    printf 'openQA SSH key is missing. Run ./openqa/prepare.sh and ./openqa/start.sh first.\n' >&2
    exit 1
fi
ssh_args=(
    -i "$runtime_dir/id_ed25519"
    -p "$ssh_port"
    -o BatchMode=yes
    -o ConnectTimeout=5
    -o StrictHostKeyChecking=accept-new
    -o "UserKnownHostsFile=$runtime_dir/known_hosts"
    -o ServerAliveInterval=15
    -o ServerAliveCountMax=3
)

# Send readable shell source through SSH to Podman rather than nesting quoted
# commands. -i carries standard input into the container. pipefail preserves a
# failed job's status even though tee successfully saves its diagnostic output.
if timeout 3600s ssh "${ssh_args[@]}" openqa@127.0.0.1 \
    'sudo -n podman exec -i openqa bash -s' \
    <"$repo_root/openqa/container/schedule-smoke.sh" 2>&1 | tee "$runtime_dir/smoke-job.txt"; then
    printf 'Smoke job passed. Output: %s/smoke-job.txt\n' "$runtime_dir"
else
    printf 'Smoke job failed or timed out. Inspect %s/smoke-job.txt and the job results in the web UI.\n' "$runtime_dir" >&2
    exit 1
fi
