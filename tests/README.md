# Local boot test

## Shell workflow checks

Run the fast VM lifecycle regression checks from the project root:

```sh
python3 -m unittest discover -s tests -p 'test_vm_workflows.py' -v
```

These run the builder/openQA entry points in a temporary directory with fake
process state and SSH/network commands. They need Bash, Python 3, `jq`, `ps`, and
standard coreutils, do not download images, and never signal real processes.
They check repeated start/stop (including from another working directory),
changed ports, stale or unrelated PIDs, shutdown failure, firmware layouts,
refusing preparation while a VM is running, and checksum verification of
downloaded and cached Fedora bases. The smoke wrapper is also checked for
finding its container-side script and preserving remote errors and diagnostics.
The installation scheduler checks cover ISO integrity, job failure, offline
QEMU arguments, and publication of the installed disk. The health tests check
installation provenance, deployment identity, monitor failures and detection of
changes to the published disk.

For the shell files changed by the shared-VM refactor:

```sh
files=(
    scripts/lib/*.sh
    builder/*.sh builder/guest/*.sh
    openqa/*.sh openqa/container/*.sh
    scripts/test-boot.sh
)
for file in "${files[@]}"; do
    bash -n "$file"
done
shellcheck -x "${files[@]}"
shfmt -d -i 4 -ci "${files[@]}"
```

Run these commands in Bash with ShellCheck and shfmt installed. The coding
conventions are in [`../CODING_STANDARDS.md`](../CODING_STANDARDS.md).

## Full boot check

Run the first-boot smoke test from the project folder:

```sh
./scripts/test-boot.sh
```

The script builds the current desktop image inside the Fedora builder VM, then
adds a test-only account and SSH key, builds a QCOW2 disk, and boots that disk
on the host with QEMU/KVM and UEFI. The SSH account and key exist only in this
test image; they are not added to the production `Containerfile` or published
image.

The test waits for SSH, then verifies that:

- The VM booted the exact image built for this run.
- `graphical.target` and `gdm.service` are active.
- Systemd reports no failed units.
- The update timer is enabled.
- The effective update service runs
  `/usr/libexec/bootc-gnome-upgrade` without `--apply`.
- Native Bazaar, seeded system Apostrophe, its delivery record, and the
  non-enumerated system Flathub configuration survive installation.
- Fedora's Flatpak remote-creation service is masked and the system Flatpak
  delivery timer is enabled.

This is a headless boot check: it verifies that GDM and the graphical systemd
target are active, not that a person can see or interact with the login screen.
It does not stage an update, reboot into one, or test rollback.

The [Flatpak lifecycle tests](flatpak/README.md) additionally cover remote repair,
delivery/retry history, a real signed Apostrophe runtime transition, and actual
offline Anaconda installation with GNOME app workflows. They also provide an
online overlay test of Bazaar's normal per-user Get/Install path.

## Requirements

- Prepare the local Fedora builder VM using `builder/README.md`.
- Host QEMU with KVM access, OVMF firmware, `qemu-img`, SSH tools, and `timeout`.
- Network access for the builder to pull base/package images when they are not
  already cached.
- The default test SSH port, `2233`, must be available. Override it with
  `BOOT_TEST_SSH_PORT`; the VM defaults are 4 CPUs and 6 GiB RAM, configurable
  with `BOOT_TEST_CPUS` and `BOOT_TEST_MEMORY_MB`.

The harness starts and stops the builder VM only if it started it. If the
builder was already running, it leaves it running. Test QCOW2 files, temporary
SSH keys, serial output, effective unit files, and health results are retained
under the ignored `output/boot-tests/<run-id>/` directory.

An exit status of zero means every boot assertion passed. On failure, review
`health-check.txt`, `bootc-status.txt`, `update-units.txt` (effective settings),
`unit-files.txt` (vendor units and drop-ins), `failed-units.txt`, `journal.txt`,
`serial.log`, and `qemu.log` in the run's output directory.
