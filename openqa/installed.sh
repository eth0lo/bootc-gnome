#!/usr/bin/env bash
# Run ./openqa/installed.sh health BUILD after install.sh. Requires the openQA VM,
# xorriso, Python 3, tar and the saved installation run. Keep each attempt's
# test CD and logs alongside the build. Only the guest overlay is disposable.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
scenario="$1"
monitor_timeout_seconds=1200
case "$scenario" in
    health | desktop | remotes) ;;
    provisioning | runtime | bazaar)
        monitor_timeout_seconds=2400
        ;;
    *)
        printf "Expected health, desktop, remotes, provisioning, runtime or bazaar\n" >&2
        exit 1
        ;;
esac
build="$2"
if [[ ! "$build" =~ ^bootc-[0-9]{8}T[0-9]{6}Z-[a-zA-Z0-9]{8}$ ]]; then
    printf 'Use the BUILD identifier printed by install.sh\n' >&2
    exit 1
fi
run="output/openqa/runs/$build"
attempt="$(mktemp -d "$run/$scenario-XXXXXXXX")"
name="$build-${attempt##*/}"
job="$(sed -nE 's#^Installed baseline for /tests/([0-9]+): HDD_1=.*#\1#p' "$run/job.log")"
if [[ ! "$job" =~ ^[0-9]+$ ]]; then
    printf 'No successful installation found in %s/job.log\n' "$run" >&2
    exit 1
fi
(cd "$run" && sha256sum --check SHA256SUMS)
read -r iso_hash _ <"$run/SHA256SUMS"
# ISO assembly changes the OCI manifest digest. Compare the deployment
# against the manifest shipped to Anaconda, not the builder's local tag.
xorriso -report_about SORRY -osirrox on -indev "$run/install.iso" \
    -extract /container/index.json "$attempt/index.json"
digest="$(python3 - "$attempt/index.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as index:
    manifest, = json.load(index)["manifests"]
print(manifest["digest"])
PY
)"
if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    printf 'Invalid manifest digest in %s/index.json\n' "$attempt" >&2
    exit 1
fi
xorriso -as mkisofs -quiet -R -o "$attempt/checks.iso" openqa/bootc/data tests/boot/check-boot.sh tests/flatpak/check-update.sh tests/flatpak/runtime_history.py
./openqa/start.sh
runtime=output/openqa/runtime
remote=(
    ssh -i "$runtime/id_ed25519" -p "${OPENQA_SSH_PORT:-2244}"
    -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$runtime/known_hosts"
    -o ServerAliveInterval=15 -o ServerAliveCountMax=3
    openqa@127.0.0.1 sudo -n podman exec -i openqa
)
share=/var/lib/openqa/share
timeout 120 "${remote[@]}" "bash -c 'cat >$share/factory/iso/$name.iso'" <"$attempt/checks.iso"
tar -C openqa/bootc -cf - . | timeout 120 "${remote[@]}" \
    "bash -c 'mkdir $share/tests/$name && tar -C $share/tests/$name -xf -'"
printf 'Results at http://127.0.0.1:%s/tests?match=%s\n' "${OPENQA_WEB_PORT:-1080}" "$build"
timeout "$monitor_timeout_seconds" "${remote[@]}" bash -s -- "$build" "$name" "$job" "$iso_hash" "$digest" "$scenario" \
    <openqa/container/schedule-installed.sh 2>&1 | tee "$attempt/job.log"
