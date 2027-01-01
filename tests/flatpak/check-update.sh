#!/usr/bin/bash
# Run bash /mnt/check-update.sh as root in an online openQA guest or use
# bash /tests/check-update.sh in the disposable image container. Trace the
# signed update to the console and remove the temporary installation on exit.
set -euo pipefail
export LC_ALL=C TERM=dumb
set -x

# Keep two runtime branches on disk, away from the seeded system installation.
scratch="$(mktemp -d /var/tmp/runtime-XXXXXXXX)"
trap 'rm -rf "$scratch"' EXIT
export FLATPAK_SYSTEM_DIR="$scratch/system" HOME="$scratch/home"
mkdir "$HOME"
app=org.gnome.gitlab.somas.Apostrophe//stable

# Inspect the actual installation without repairing policy during the test.
check_sources() {
    flatpak remotes --system --columns=name,url,options,filter
    python3 - <<'PY'
import gi
gi.require_version("Flatpak", "1.0")
from gi.repository import Flatpak

system = Flatpak.Installation.new_system(None)
apps = system.get_remote_by_name("flathub", None)
runtimes = system.get_remote_by_name("flathub-runtimes", None)
assert apps.get_noenumerate() and apps.get_gpg_verify()
assert runtimes.get_gpg_verify()
assert runtimes.get_filter() == "/usr/share/bootc-gnome/flathub-runtimes.filter"
PY
}

/usr/libexec/bootc-gnome-flathub system
check_sources
catalog="$(timeout 120 flatpak remote-ls --system --app flathub-runtimes)"
[[ -z "$catalog" ]]
flatpak install --system --assumeyes --noninteractive flathub "$app"
app="$(flatpak info --system --show-ref "$app")"
target="$(flatpak info --system --show-commit "$app")"
current_runtime="$(flatpak info --system --show-runtime "$app")"
printf 'Stable target %s %s %s\n' "$app" "$target" "$current_runtime"

# Leave time for the ordinary update within the guest's 28-minute limit.
if selection="$(timeout 900 python3 "$(dirname "${BASH_SOURCE[0]}")/runtime_history.py" "$app" "$target" "$current_runtime")"; then
    read -r old old_runtime <<<"$selection"
else
    status=$?
    if [[ "$status" == 124 ]]; then
        printf 'FAIL: runtime discovery and downgrade timed out after 900 seconds\n' >&2
    fi
    exit "$status"
fi
[[ "$(flatpak info --system --show-runtime "$app")" == "$old_runtime" ]]
[[ "$(flatpak info --system --show-commit "$app")" == "$old" ]]
flatpak info --system "runtime/$old_runtime"

# Only the application update may bring the missing runtime back.
flatpak uninstall --system --assumeyes --noninteractive "runtime/$current_runtime"
installed="$(flatpak list --system --runtime --columns=ref)"
if grep -Fxq "$current_runtime" <<<"$installed"; then
    printf 'FAIL: newer runtime is still installed\n' >&2
    exit 1
fi
flatpak update --system --assumeyes --noninteractive "$app"
stable="$(flatpak remote-info --system --show-commit flathub "$app")"
if [[ "$stable" != "$target" ]]; then
    printf 'FAIL: stable changed from %s to %s. Rerun the job.\n' "$target" "$stable" >&2
    exit 1
fi
flatpak info --system "$app"
flatpak info --system "runtime/$current_runtime"
updated="$(flatpak info --system --show-commit "$app")"
[[ "$updated" == "$target" ]]
[[ "$(flatpak info --system --show-runtime "$app")" == "$current_runtime" ]]
[[ "$(flatpak info --system --show-origin "$app")" == flathub ]]
[[ "$(flatpak info --system --show-origin "runtime/$current_runtime")" == flathub-runtimes ]]
check_sources
printf 'PASS: signed Apostrophe update automatically resolves its new system runtime\n'
