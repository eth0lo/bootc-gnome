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

## Desktop workflows

The [offline desktop job](../../openqa/README.md#offline-desktop-acceptance)
opens Bazaar and edits, previews, saves and reopens Markdown in Apostrophe.
It retains screenshots and verifies the exact saved bytes.

The [online Bazaar job](../../openqa/README.md#bazaar-user-installation)
uses the search result's Get button. It verifies both installation scopes
and the system Flathub policy before and after the installation.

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
