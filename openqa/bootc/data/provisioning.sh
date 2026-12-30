#!/usr/bin/env bash
# Run bash /mnt/provisioning.sh as root on an online openQA overlay with
# NetworkManager. Leave the scratch installation there and trace to serial0.
set -euo pipefail
export LC_ALL=C TERM=dumb
set -x

# Explicitly mark only the guest's active connection as unmetered. Check
# the same global D-Bus property the delivery service reads.
nm-online -q -t 60
device="$(ip -4 route show default | awk 'NR == 1 {print $5}')"
nmcli device modify "$device" connection.metered no
metered="$(busctl --system get-property org.freedesktop.NetworkManager \
    /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Metered)"
[[ "$metered" == 'u 2' ]]

# Use disk-backed storage for the runtime. Neither the seeded app nor
# the baseline delivery marker can satisfy this fresh installation.
scratch="$(mktemp -d /var/tmp/provisioning-XXXXXXXX)"
export FLATPAK_SYSTEM_DIR="$scratch/system"
state="$scratch/state"
app=org.gnome.gitlab.somas.Apostrophe
/usr/libexec/bootc-gnome-flathub system
flatpak remotes --system --columns=name,url,options,filter
refs="$(flatpak list --system --columns=ref)"
[[ -z "$refs" ]]
catalog="$(timeout 120 flatpak remote-ls --system --app flathub-runtimes)"
[[ -z "$catalog" ]]

timeout 1500 /usr/libexec/bootc-gnome-flatpak-defaults --state-dir "$state"
flatpak info --system "$app//stable"
runtime="$(flatpak info --system --show-runtime "$app//stable")"
flatpak info --system "runtime/$runtime"
app_origin="$(flatpak info --system --show-origin "$app//stable")"
runtime_origin="$(flatpak info --system --show-origin "runtime/$runtime")"
[[ "$app_origin" == flathub && "$runtime_origin" == flathub-runtimes ]]
[[ -f "$state/$app" && ! -s "$state/$app" ]]

flatpak uninstall --system --noninteractive --assumeyes "$app"
/usr/libexec/bootc-gnome-flatpak-defaults --state-dir "$state"
[[ -f "$state/$app" ]]
apps="$(flatpak list --system --app --columns=application)"
if grep -Fxq "$app" <<<"$apps"; then
    printf 'Removed Apostrophe was reinstalled\n' >&2
    exit 1
fi
printf 'PASS: system app and runtime delivered, removal respected\n'
