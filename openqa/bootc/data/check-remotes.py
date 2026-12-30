"""Check the real Flatpak installation in the disposable offline guest."""

from hashlib import sha256
from pathlib import Path
import subprocess
import sys

import gi

gi.require_version("Flatpak", "1.0")
from gi.repository import Flatpak, GLib

vendor = Path("/usr/share/bootc-gnome")
definition = (vendor / "flathub.flatpakrepo").read_bytes()
expected_url = Flatpak.Remote.new_from_file("flathub", GLib.Bytes.new(definition)).get_url()
scope = sys.argv[1]
user = scope == "user"
state = Path.home() / ".cache" if user else Path("/var/lib/bootc-gnome-flatpaks")
repo = Path.home() / ".local/share/flatpak/repo" if user else Path("/var/lib/flatpak/repo")


def repair_and_check():
    subprocess.run(["/usr/libexec/bootc-gnome-flathub", scope], check=True)
    subprocess.run(["flatpak", "remotes", f"--{scope}", "--columns=name,url,options,filter"], check=True)
    installation = (Flatpak.Installation.new_user(None) if user
                    else Flatpak.Installation.new_system(None))
    remotes = {remote.get_name(): remote for remote in installation.list_remotes(None)}
    assert set(remotes) == ({"flathub"} if user else {"flathub", "flathub-runtimes"})
    for name, remote in remotes.items():
        assert remote.get_url() == expected_url
        assert remote.get_gpg_verify() and not remote.get_disabled()
        assert not remote.get_nodeps()
        assert remote.get_noenumerate() == (not user and name == "flathub")
        data = definition
        if name == "flathub-runtimes":
            policy = vendor / "flathub-runtimes.filter"
            assert remote.get_filter() == str(policy)
            rules = [line.strip() for line in policy.read_text().splitlines()
                     if line.strip() and not line.startswith("#")]
            assert rules == ["deny *", "allow runtime/*"]
            data += policy.read_bytes()
        else:
            assert not remote.get_filter()
        assert (state / f"{name}.definition").read_text() == sha256(data).hexdigest()
        assert (repo / f"{name}.trustedkeys.gpg").stat().st_size > 0


repair_and_check()
if user:
    # Change only the stored digest and remove the key. Matching flags alone
    # must not cause the helper to skip importing the image's key again.
    keyring = repo / "flathub.trustedkeys.gpg"
    original = keyring.read_bytes()
    keyring.unlink()
    (state / "flathub.definition").write_text("previous-image-definition")
    repair_and_check()
    assert keyring.read_bytes() == original
    subprocess.run(["flatpak", "remote-modify", "--user", "--disable", "flathub"], check=True)
    repair_and_check()
    subprocess.run(["flatpak", "remote-delete", "--user", "flathub"], check=True)
    repair_and_check()
