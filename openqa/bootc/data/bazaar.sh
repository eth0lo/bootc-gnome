#!/usr/bin/env bash
# Run bash /mnt/bazaar.sh prepare then verify as root on the online guest
# overlay. Remove the seeded app only during preparation. Log to serial0.
set -euo pipefail
export TERM=dumb LC_ALL=C
set -x

app=org.gnome.gitlab.somas.Apostrophe
if [[ "$1" == prepare ]]; then
    # Require the graphical session before exercising Bazaar on this account.
    [[ -S "/run/user/$(id -u openqa)/wayland-0" ]]
    nm-online -q -t 60
    flatpak info --system "$app//stable"
    flatpak uninstall --system --assumeyes --noninteractive "$app//stable"
    user_apps="$(runuser -u openqa -- flatpak list --user --app --columns=application)"
    if grep -Fxq "$app" <<<"$user_apps"; then
        printf 'Apostrophe is already installed for openqa\n' >&2
        exit 1
    fi
elif [[ "$1" == verify ]]; then
    runuser -u openqa -- flatpak info --user "$app//stable"
else
    exit 1
fi

system_apps="$(flatpak list --system --app --columns=application)"
if grep -Fxq "$app" <<<"$system_apps"; then
    printf 'Unexpected system installation of Apostrophe\n' >&2
    exit 1
fi
flatpak remotes --system --columns=name,options
python3 - <<'PY'
import gi
gi.require_version("Flatpak", "1.0")
from gi.repository import Flatpak

system = Flatpak.Installation.new_system(None)
assert system.get_remote_by_name("flathub", None).get_noenumerate()
PY
