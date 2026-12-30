#!/usr/bin/env bash
# Runs INSIDE the builder VM, sent by builder/start.sh over SSH.
# Requires sudo, Podman, and Python 3 installed by cloud-init. Checks readiness
# without building an image or changing the VM's configuration.
set -euo pipefail

# Builds need root-owned Podman storage inside the guest. -n refuses a password
# prompt if cloud-init did not configure the builder account as expected.
sudo -n true
sudo -n podman info --format '{{.Host.Security.Rootless}}' | grep -qx false

# Cloud-init should expand the Fedora image's small root filesystem to the
# virtual disk size. Verify total capacity before attempting a large build.
python3 - <<'PY'
import shutil

minimum_size_bytes = 80 * 1024**3
actual_size_bytes = shutil.disk_usage("/").total
if actual_size_bytes < minimum_size_bytes:
    raise SystemExit(f"Builder root filesystem is smaller than 80 GiB: {actual_size_bytes} bytes")
PY
