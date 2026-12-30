#!/usr/bin/env bash
# Run bash /mnt/remotes.sh as root inside the offline openQA overlay.
# Exercise the installed helpers and leave the modified state on that overlay.
# Traces and the observed remote properties go to serial0.
set -euo pipefail
export TERM=dumb LC_ALL=C
set -x

# Start with a clean account installation even if login configured Flathub.
home="$(runuser -u openqa -- mktemp -d)"
runuser -u openqa -- env HOME="$home" XDG_DATA_HOME="$home/.local/share" \
    XDG_CACHE_HOME="$home/.cache" XDG_CONFIG_HOME="$home/.config" \
    python3 -u /mnt/check-remotes.py user

flatpak remote-modify --system --disable --enumerate flathub
flatpak remote-modify --system --no-filter --no-use-for-deps flathub-runtimes
python3 -u /mnt/check-remotes.py system
flatpak info --system org.gnome.gitlab.somas.Apostrophe//stable
printf 'PASS: offline configuration, key reimport and policy repair\n'
