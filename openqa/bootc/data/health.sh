#!/usr/bin/env bash
# Run as root inside the installed guest with bash /mnt/health.sh DIGEST.
# The read-only test CD supplies the checks. Output goes to openQA's serial log.
set -euo pipefail

# Serial output is a terminal. Disable interactive pagers and color codes.
export SYSTEMD_PAGER=cat SYSTEMD_COLORS=0 TERM=dumb
expected_digest="${1:?missing ISO image digest}"
timeout 60 systemctl is-system-running --wait || systemctl --failed
journalctl -b -k --no-pager -n 15
systemctl --failed --no-pager
deployment="$(bootc status --json)"
printf '%s\n' "$deployment"
systemctl cat bootc-fetch-apply-updates.{service,timer} bootc-gnome-flatpak-defaults.timer
systemctl show bootc-fetch-apply-updates.service -p ExecStart -p DropInPaths
journalctl -b --no-pager -p warning -n 60 -u gdm.service -u bootc-fetch-apply-updates.service -u bootc-gnome-flatpak-defaults.service
python3 /mnt/check-deployment.py "$expected_digest" <<<"$deployment"
if rpm -q gnome-software || rpm -q PackageKit; then
    printf 'Unexpected OS update provider installed\n' >&2
    exit 1
fi
bash /mnt/check-boot.sh
