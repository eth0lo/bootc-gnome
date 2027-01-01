# Production ISO coverage

Run [the full local suite](../openqa/README.md#full-local-suite) for one
installation and six independent boots of the installed disk. Job names
below match the openQA results. The [Flatpak assertion table](flatpak/README.md#automated-checks)
details the individual repair, delivery and runtime checks.

| Previous assertion | Where to verify it |
| --- | --- |
| Boot harness builds a unique QCOW2, checks its structure, reaches SSH and reads the test image marker | `offline_install` verifies the transferred ISO checksum and boots the published installation through GDM. `installed_health` compares the booted digest to the ISO manifest and both image references to the local production tag. The old QCOW2, marker, injected SSH account and sshd readiness were specific to that fixture. |
| Graphical default and active target, active GDM, zero failed units | `installed_health` runs [check-boot.sh](../openqa/bootc/data/check-boot.sh). The installer and desktop jobs also exercise actual login. |
| OS update timer enabled, effective service calls the upgrade helper without automatic reboot | The same script checks the enabled timer, helper path and absence of `--apply`. Inspect the unit files and effective command in the health serial log. |
| Native Bazaar version, release and vendor, stable system Apostrophe, delivery marker | The shared health script checks all four on the installed production image. |
| System Flathub hidden, no Fedora remote, Fedora setup masked, delivery timer enabled | The health script checks remote options and both units. `installed_remotes` also verifies each remote individually. |
| Real Flatpak container tests for user and system setup, repair, keys and runtime filter | `installed_remotes` exercises the installed helper offline with a fresh user home and damaged system configuration. |
| Unmetered delivery into an empty installation, origin and dependency selection, marker and removal | `installed_provisioning` uses real NetworkManager and Flathub with isolated system data and state. |
| Signed downgrade, removing the newer runtime and updating just the app | `installed_runtime` uses the [update check](../openqa/bootc/data/check-update.sh) and live signed history. |
| Offline Xvfb smoke test finds visible Bazaar and Apostrophe windows | `installed_desktop` matches Bazaar controls and the system editor in GNOME. Editing, rendered preview, save, reopen and byte comparison further verify usability. |
| Unattended UEFI installation on a blank disk without networking, completion and first boot | `offline_install` boots the production ISO with KVM and no NIC, drives graphical Anaconda, reboots, logs in, reaches GNOME and shuts down. This replaces the kickstart completion marker, SSH and forced graphical target. |
| ISO first-boot RPM, system app, marker, user helper, both remote listings, GDM and failed units | `installed_health` checks the packages, marker and services. `installed_remotes` runs the user helper and validates the properties previously printed for each scope. |
| Online overlay, Wayland session, remove system app, search for Apostrophe and activate the ordinary install action | `installed_bazaar` checks the Wayland socket, verifies both scopes empty after removal and drives Search and Get with keyboard and mouse. The disposable account and isolated overlay replace the autologin fixture. Visual interaction covers the workflow, without testing the accessibility API itself. |
| User stable installation, no system copy, system Flathub stays hidden | `installed_bazaar` waits for Open without credentials, checks user info, system app inventory and remote policy. The scheduler checks the original disk checksum after each scenario. |

The [offline Python tests](flatpak/README.md#automated-checks) remain separate.
Manual multi-user checks, other Bazaar entry points and OS update activation
and recovery are outside this suite.

## First passing full run

On 2027-01-01, `./scripts/test.sh` exited zero for
`bootc-20270101T110139Z-CgKDaWqf`. The ISO SHA-256 was
`ce7aed7e340798a3a6ffeb23a70c33166dee53a2926bac1ef9aab9855a14b6c7`.
All six downstream logs reported an unchanged baseline.

These results belong to the original local openQA VM on port 1080.
The corresponding host logs are in
`output/openqa/runs/bootc-20270101T110139Z-CgKDaWqf/`.

| Job | Local result |
| --- | --- |
| Offline installation | [289](http://127.0.0.1:1080/tests/289) |
| Health | [290](http://127.0.0.1:1080/tests/290) |
| Desktop | [291](http://127.0.0.1:1080/tests/291) |
| Remote repair | [292](http://127.0.0.1:1080/tests/292) |
| Provisioning | [293](http://127.0.0.1:1080/tests/293) |
| Runtime transition | [294](http://127.0.0.1:1080/tests/294) |
| Bazaar | [295](http://127.0.0.1:1080/tests/295) |
