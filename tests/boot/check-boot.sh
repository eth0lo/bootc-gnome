#!/usr/bin/bash
# Run as root with bash check-boot.sh on the installed desktop guest.
# Read system state and print assertions to the caller's evidence log.
set -euo pipefail
trap 'printf "Failed health assertion on line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

[[ "$(systemctl get-default)" == graphical.target ]]
systemctl is-active --quiet graphical.target
systemctl is-active --quiet gdm.service
systemctl is-enabled --quiet bootc-fetch-apply-updates.timer
systemctl is-enabled --quiet bootc-gnome-flatpak-defaults.timer
[[ "$(systemctl is-enabled flatpak-add-fedora-repos.service)" == masked ]]
[[ "$(rpm -q --qf '%{VERSION}-%{RELEASE} %{VENDOR}' bazaar)" == "0.9.3-4.fc44 Fedora Copr - user ublue-os" ]]
flatpak info --system org.gnome.gitlab.somas.Apostrophe//stable
[[ -f /var/lib/bootc-gnome-flatpaks/org.gnome.gitlab.somas.Apostrophe ]]
remotes="$(flatpak remotes --system --columns=name,options)"
[[ "$remotes" == *flathub*no-enumerate* ]]
[[ "$remotes" != *fedora* ]]

failed_units="$(systemctl --failed --no-legend --plain)"
if [[ -n "$failed_units" ]]; then
    printf 'Systemd reports failed units:\n%s\n' "$failed_units" >&2
    exit 1
fi

service_exec="$(systemctl show bootc-fetch-apply-updates.service --property=ExecStart --value)"
if [[ "$service_exec" != *"/usr/libexec/bootc-gnome-upgrade"* ]]; then
    printf 'Unexpected update service command: %s\n' "$service_exec" >&2
    exit 1
fi
if [[ "$service_exec" == *"--apply"* ]]; then
    printf 'Update service would apply/reboot automatically: %s\n' "$service_exec" >&2
    exit 1
fi

printf 'PASS: graphical.target and gdm.service are active\n'
printf 'PASS: systemd reports no failed units\n'
printf 'PASS: bootc update timer is enabled and its command does not use --apply\n'
printf 'PASS: native Bazaar, seeded Apostrophe, delivery record, and Flathub policy are present\n'
printf 'Boot ID: %s\n' "$(</proc/sys/kernel/random/boot_id)"
