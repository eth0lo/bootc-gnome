# Flatpak lifecycle acceptance

Use Apostrophe (`org.gnome.gitlab.somas.Apostrophe`) for all application-lifecycle
checks. A native Bazaar build and configured remotes are not by themselves proof
that GUI source selection or an offline Anaconda installation works.

## Automated checks

Offline delivery and runtime selection tests simulate Flatpak and NetworkManager commands.

```sh
python3 -m unittest discover -s tests/flatpak -v
```

The tests cover metered/unknown/offline deferral, retry after partial installation,
recognition of an existing system app, manifest additions, invalid IDs, and
preserving a user removal. Runtime tests cover newest-first selection, numeric
branch ordering, incompatible or pruned revisions, exhausted history, moving
stable targets and fatal lookup or verification errors. Live installation
and GUI behavior require the guest checks.

Run the [openQA Flatpak scenarios](../../openqa/README.md#flatpak-remote-repair-and-delivery)
on independent copies of the installed baseline. The table maps the former
container checks to the guest assertions.

| Former check | Replacement coverage |
| --- | --- |
| `check-remotes.sh` initial user setup | `installed_remotes` starts with a clean user home and checks that only enabled, enumerated Flathub exists with a nonempty keyring. |
| Lost key and old definition digest | With flags unchanged, the user check removes the key, writes a stale digest and requires the original key bytes and current digest after repair. |
| Disabled and deleted user remote | Each change triggers a separate repair and a full policy check. |
| Disabled, enumerated system Flathub | System repair restores enabled, non-enumerated Flathub and preserves stable system Apostrophe. |
| Presence of flathub-runtimes | The offline check repairs its filter and dependency flag, checks both system keyrings and validates the filter rules and digest. |
| `check-provisioning.sh` empty system installation and unmetered fixture | `installed_provisioning` checks for zero refs, uses fresh delivery state and verifies NetworkManager reports explicitly unmetered. |
| Real stable system Apostrophe installation | The online check requires the app from Flathub, its declared runtime from the runtime-only view, no apps listed by that view and an empty delivery marker. |
| Removal followed by delivery | After uninstall and a second run the marker remains and the system app list excludes Apostrophe. |
| `check-update.sh` signed downgrade and update | [`installed_runtime`](../../openqa/README.md#signed-apostrophe-runtime-transition) runs the same check, including missing-runtime discovery, system origins and non-enumerated application policy. |

The signed update check can also run in a disposable builder VM container
with network access. It changes Flatpak state.

```sh
sudo podman run --rm \
  -v "$PWD/tests/flatpak:/tests:ro,z" localhost/bootc-gnome:local \
  bash /tests/check-update.sh
```

The check needs live access to Flathub. It records the installed stable
commit and examines earlier signed Apostrophe revisions newest first until
it finds an available lower GNOME Platform branch for the same architecture.
After downgrade it removes the newer runtime and updates only the application.
The runtime-only source must restore the missing dependency without exposing
an application catalog. The temporary installation is removed on exit.

Check the trace for skipped candidates and the exact selected and target
commits. If history is exhausted, check whether Flathub still offers an older
revision and its matching runtime.
Investigate connection failures, timeouts, unreadable metadata or signature
errors separately. If stable changed, repeat the container command above or
run `./openqa/runtime.sh BUILD` with the passing installation identifier.
See [openQA diagnostics](../../openqa/README.md#signed-apostrophe-runtime-transition).

The existing `scripts/test-boot.sh` also checks native Bazaar, system Apostrophe,
its initial delivery record, and system remote policy on a booted QCOW2.

For offline window-creation smoke checks, build a test-only derivative with
Xvfb/xdotool (these tools are not added to production):

```sh
sudo podman build --build-arg BASE_IMAGE=localhost/bootc-gnome:local \
  -f tests/flatpak/Containerfile -t localhost/bootc-gnome:flatpak-desktop-test .
sudo podman run --rm --privileged --network=none \
  localhost/bootc-gnome:flatpak-desktop-test \
  run-flatpak-desktop-test
```

Privileges are confined to the disposable builder VM. Window creation is a smoke
check, not evidence of editing, preview, correct source selection, or ISO delivery.

## Offline desktop acceptance

Use the [openQA desktop job](../../openqa/README.md#offline-desktop-acceptance)
for the offline Bazaar launch and Apostrophe editing, preview, save and
reopen checks. It retains screenshots and verifies the exact saved bytes.

## Unattended ISO setup for online Bazaar testing

With a built production ISO available locally:

```sh
python3 tests/flatpak/test-iso.py output/flatpak-iso/install.iso
```

This unattended Anaconda test uses the ISO's kernel, installer and embedded
container, a blank 32 GiB test disk, UEFI, and **no network device during
installation**. A separate OEMDRV disc supplies test-only answers and an
ephemeral SSH key; the production ISO/image is not modified. At first boot,
restricted QEMU networking allows host-forwarded SSH but blocks Internet and
host-service access. This step checks provisioning and GDM.
The online overlay below enables automatic login for the disposable account.

Requirements are host QEMU/KVM, OVMF, `qemu-img`, `xorriso`, Python 3, and OpenSSH.
The default SSH port is 2244 (`--port` overrides it). Evidence, disks and the
test-only private key stay under ignored `output/flatpak-iso-tests/<run>/`.
`--resume <run-directory>` rechecks an already installed test disk.

The [openQA Bazaar job](../../openqa/README.md#bazaar-user-installation)
covers the search-result path with screenshots, keyboard and mouse. It
checks both installation scopes and the system Flathub policy before
and after installation. Detail pages, app links and multi-user behavior
remain separate checks.

To run the older accessibility check, reuse the ISO installation above
with an **online disposable disk overlay**:

```sh
python3 tests/flatpak/test-iso.py output/flatpak-iso/install.iso \
  --resume output/flatpak-iso-tests/<run> --online
```

This removes system Apostrophe in the overlay, searches for it in Bazaar,
activates the normal Get/Install controls through accessibility, and verifies the
result is user-only while system Flathub remains non-enumerated. It preserves the
original offline-installed disk. This covers the search-result installation path;
other UI entry points and explicit source-menu visibility still need inspection.

### Additional desktop checks

1. Build the production ISO and install it into a new UEFI VM with its network
   device disconnected. Keep it disconnected through first login.
2. Confirm Bazaar opens. A cold offline Flathub catalog may be unavailable; the
   store must still launch without attempting an OS update.
3. Launch Apostrophe, enter Markdown, open preview, save into Documents, close
   and reopen the file. Verify `flatpak info --system` reports the app and runtime.
   Optional TeXLive/PDF functionality is outside the baseline.
4. Create a second desktop account. Verify shared Apostrophe launches, settings
   are per-user, and `flatpak remotes --user` contains enabled Flathub. Verify no
   Fedora remotes were created and no system units failed.
5. Restore networking. Delete/disable each Flathub remote and verify the matching
   system/user service repairs it. Repeat at a new account's first Bazaar launch.

## Bazaar source-selection and update gates

In disposable test installations:

- With system Apostrophe present, verify Bazaar recognizes the installed system
  app. An authorized system-app update must preserve system scope.
- Remove system Apostrophe through Bazaar with appropriate authorization. Wait
  for provisioning and reboot; it must stay removed. Keep the completion record.
- Search for Apostrophe through Bazaar and install it again. Verify it appears
  in `flatpak list --user`, not `flatpak list --system`, without an administrator
  prompt or a system-install source choice. Check search, detail, and app-link
  entry points supported by the selected release.
- Repeat in another account to verify independent user installations.
- For a real update test, use an older available signed Apostrophe revision in a
  disposable installation, then update through Bazaar to current stable. Verify
  document data survives and scope is unchanged. Also test a new runtime branch
  when available; non-enumerated remotes can affect dependency discovery.
- Confirm Bazaar has no OS-update interface; its native package changes only
  with the bootc image.

Do not bypass an observed scope-selection problem by adding a Bazaar patch or
exposing ordinary system installation. Report it as a blocker for this design.

## Future-default delivery and bootc persistence

Start with a test image whose default manifest omits Apostrophe. Upgrade to one
that includes it. Test offline, metered, and unknown metering first: no download
and no completion record. On an unmetered connection, run the service and verify
system app/runtime installation and a completion record. Interrupt a download;
retry must recover. Remove Apostrophe after success, then exercise reboot, a new
OS image, rollback, and unrelated manifest additions: it must remain removed.
Removing a default from the manifest must not uninstall an existing copy.
