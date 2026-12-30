#!/usr/bin/env bash
# Run bash /mnt/desktop.sh as root after reopening the document in GNOME.
# Inspect the offline guest and log package details and byte differences on serial.
set -euo pipefail

rpm -q bazaar
app=org.gnome.gitlab.somas.Apostrophe
flatpak info --system "$app//stable"
runtime="$(flatpak info --system --show-runtime "$app//stable")"
flatpak info --system "runtime/$runtime"

document=/home/openqa/flatpak-offline.md
printf '# Offline ISO test\n\nEdited and saved through Apostrophe without networking.\n' |
    cmp - "$document"
printf 'Saved Markdown matches byte for byte.\n'
