#!/usr/bin/env bash
# Build the production ISO once and install it offline with openQA.
# Run ./openqa/install.sh after preparing both VMs. Requires the builder
# and openQA host tools plus flock, tar, sha256sum and timeout.
# Reuses both VMs. Keeps build evidence under output/openqa/runs/ and
# the ISO, tests, results and successful baseline in the openQA container.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
runtime=output/openqa/runtime
mkdir -p output/openqa/runs
# The builder checkout and its ISO output are shared across invocations.
exec 9>output/openqa/install.lock
if ! flock -n 9; then
    printf 'An installation is already using the builder. Wait for it to finish.\n' >&2
    exit 1
fi

run="$(mktemp -d "output/openqa/runs/bootc-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")"
build="${run##*/}"
printf 'Build %s. Logs in %s\n' "$build" "$run"
# A background QEMU process must not retain the lock after this command exits.
./builder/start.sh 9>&-
./openqa/start.sh 9>&-
./builder/sync.sh
timeout 7200 ./builder/exec.sh bash -se <<'BUILD' 2>&1 | tee "$run/build.log"
cd ~/bootc-gnome
mkdir -p output
./scripts/build-image.sh
sudo podman image inspect --format '{{.Digest}}' localhost/bootc-gnome:local >output/image-digest
touch output/iso-start
./scripts/build-iso.sh
test output/bootiso/install.iso -nt output/iso-start
BUILD
./builder/fetch.sh bootc-gnome/output/image-digest "$run"
./builder/fetch.sh bootc-gnome/output/bootiso/install.iso "$run"
image_digest="$(<"$run/image-digest")"
if [[ ! "$image_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    printf 'Invalid Podman digest. Inspect %s/image-digest\n' "$run" >&2
    exit 1
fi
iso_sum="$(cd "$run" && sha256sum install.iso)"
iso_hash="${iso_sum%% *}"
printf '%s\n' "$iso_sum" >"$run/SHA256SUMS"

# Stream into the container without a second copy on the openQA VM disk.
remote=(
    ssh -i "$runtime/id_ed25519" -p "${OPENQA_SSH_PORT:-2244}"
    -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$runtime/known_hosts"
    -o ServerAliveInterval=15 -o ServerAliveCountMax=3
    openqa@127.0.0.1 sudo -n podman exec -i openqa
)
share=/var/lib/openqa/share
timeout 1800 "${remote[@]}" "bash -c 'cat >$share/factory/iso/$build.iso'" <"$run/install.iso"
tar -C openqa/bootc -cf - . | timeout 120 "${remote[@]}" \
    "bash -c 'mkdir $share/tests/$build && tar -C $share/tests/$build -xf -'"
printf 'Results at http://127.0.0.1:%s/tests?match=%s\n' "${OPENQA_WEB_PORT:-1080}" "$build"
if ! timeout 3600 "${remote[@]}" bash -s -- "$build" "$iso_hash" "$image_digest" \
    <openqa/container/schedule-install.sh 2>&1 | tee "$run/job.log"; then
    printf 'Installation failed or timed out. Inspect %s/job.log and the openQA results.\n' "$run" >&2
    exit 1
fi

if [[ "${1:-}" == --suite ]]; then
    # The single worker runs one overlay at a time. Collect all failures
    # so a broken desktop check doesn't hide a delivery regression.
    status=0
    for scenario in health desktop remotes provisioning runtime bazaar; do
        printf 'Running %s for %s\n' "$scenario" "$build"
        if ./openqa/installed.sh "$scenario" "$build" 9>&-; then
            result=passed
        else
            result=failed
            status=1
        fi
        printf '%s %s\n' "$scenario" "$result" | tee -a "$run/suite.log"
    done
    printf 'Suite results for %s in %s/suite.log\n' "$build" "$run"
    exit "$status"
fi
