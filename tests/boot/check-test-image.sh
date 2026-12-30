#!/usr/bin/bash
# In the disposable SSH image, run bootc-gnome-check-boot IMAGE as root.
# Verify the test-only marker and SSH service before the shared checks.
set -euo pipefail

expected_image="${1:?expected test image name required}"
actual_image="$(</usr/share/bootc-gnome/boot-test-image)"
if [[ "$actual_image" != "$expected_image" ]]; then
    printf 'Expected test image %s, but booted image marker is %s\n' \
        "$expected_image" "$actual_image" >&2
    exit 1
fi

systemctl is-active --quiet sshd.service
printf 'PASS: booted test image %s with SSH active\n' "$actual_image"
exec /usr/local/sbin/bootc-gnome-check-health
