# Local openQA environment

This harness runs the upstream openQA single-instance container (web UI and
worker) inside a dedicated Fedora 44 VM. QEMU exposes the host's KVM device to
the VM; the VM passes it into openQA, which in turn uses KVM for the test guest.
The QEMU command uses `accel=kvm` and `-cpu host` (there is no TCG fallback),
and startup checks `/dev/kvm` in both the VM and the openQA container.

## Setup and operation

Host requirements: QEMU x86-64 with `/dev/kvm` access, OVMF, `qemu-img`,
`xorriso`, `curl`, Python 3, `ssh-keygen`, OpenSSH client, and an internet
connection. The first setup downloads the pinned Fedora 44.1.7 Cloud image.
The VM defaults to 6 vCPUs and 12 GiB RAM. Set `OPENQA_CPUS` and
`OPENQA_MEMORY_MB` to adjust these. The host SSH and web ports default to 2244
and 1080; override with `OPENQA_SSH_PORT` and `OPENQA_WEB_PORT`.

```sh
./openqa/prepare.sh
./openqa/start.sh
./openqa/smoke.sh
# Browse to http://127.0.0.1:1080 to inspect job results.
./openqa/stop.sh
```

The service creates its named container once and restarts it on later boots.
The database, credentials and results live in that container on the VM disk.
Removing the container loses those results. Cloud-init installs the service on
first boot only. The web interface is exposed on host
loopback only. Deleting `output/openqa/` removes the VM, credentials, service
data, and results.

## Full local suite

Use a host with nested KVM and enough memory for both VMs (20 GiB total
by default, plus host overhead). Install the host tools above, `rsync`,
`flock`, `tar`, `sha256sum` and `timeout`. Check the
[builder requirements](../builder/README.md) and leave loopback ports
2222, 2244 and 1080 free for the default configuration.

```sh
# Once per host
./builder/prepare.sh
./openqa/prepare.sh

# For each fresh run
./scripts/test.sh
```

Keep the working tree stable during the run. The builder synchronizes the
checkout at the start and each job stages its tests when it starts.
The command starts or reuses both VMs, builds a fresh image and ISO,
and installs once. A build or installation failure stops the suite.
The single worker then runs these checks sequentially on private writable
overlays of the published disk.

| Guest network | Required jobs in order |
| --- | --- |
| Offline | [Health](#installed-system-health), [desktop](#offline-desktop-acceptance), [remote repair](#flatpak-remote-repair-and-delivery) |
| Live Flathub | [Provisioning](#flatpak-remote-repair-and-delivery), [runtime transition](#signed-apostrophe-runtime-transition), [Bazaar](#bazaar-user-installation) |

After a downstream failure the command continues collecting results and
exits nonzero. A timeout ends monitoring and can leave work on the worker.
Check the printed results URL before retrying. Use the job video for UI
failures, `serial0.txt` for guest checks and `autoinst-log.txt` for the
worker. If no job appears, check the terminal, build log and VM logs first.

Keep `output/openqa/runs/<BUILD>/` for the build log, ISO, digests,
installer job log, `suite.log` scenario outcomes and per-attempt logs.
The job logs contain paths like `/tests/42` on the local web service.
Save any needed results before removing assets or resetting the VM.
Deleting a host run directory frees its ISO and logs and prevents targeted
reruns. It leaves the VM's assets and job results in place. Both VMs stay
running until stopped. See the [coverage map](../tests/coverage.md) and
the sections below for individual commands and retained evidence.

If the installer job immediately reports `incomplete`, read its reason on
the results page. The worker checks for space for the full 40 GiB virtual
disk after reserving 20% of the openQA VM filesystem. On the default
100 GiB VM, allow at least 60 GiB free **after** transferring the ISO.
Retained ISOs and published disks accumulate across builds. Review unused
assets in openQA before reclaiming space, preserving baselines needed for
reruns.

## Offline production installation

Prepare both VMs once, then run the installation from the repository root.
See the [builder requirements](../builder/README.md) as well as the setup
above. The host also needs `flock`, `tar`, `sha256sum`, and `timeout`.

```sh
./builder/prepare.sh
./openqa/prepare.sh
./openqa/install.sh
```

For subsequent runs, use just `./openqa/install.sh`. It starts or reuses
both VMs and synchronizes the working checkout, including uncommitted files.
Avoid other builder operations during the run. The builder runs the normal
image and ISO scripts once, using Podman's usual layer cache. The builder
and openQA service need networking. Only the nested test guest is offline.

The test boots the unmodified ISO under UEFI, accepts automatic partitioning
of a blank 40 GiB disk and creates the first administrator in Anaconda.
It keeps root locked, reboots from disk, logs in through GDM, skips
the welcome tour and checks the GNOME overview. After a clean shutdown
openQA publishes the disk. The disposable administrator is `openqa` with
a public test password defined in [the test](bootc/tests/offline_install.pm).
Keep this disk isolated and use it only for testing.

Each run has a unique BUILD. The host keeps the build log, Podman digest,
ISO, SHA-256 checksum and job output in `output/openqa/runs/<BUILD>/`.
The job settings include `IMAGE_DIGEST` and `ISO_SHA256`. The command prints
the results link and fails on build, transfer, job, offline/KVM evidence or
asset errors. Follow the printed link during installation. A one-hour
monitor timeout leaves the job on the server for inspection.

Use the reported `HDD_1=<BUILD>.qcow2` with `UEFI=1` and `HDDMODEL=virtio-blk`
in each downstream job. Let openQA create a private writable overlay and
keep the published asset unchanged. Allow space for a new ISO on the host
and for the ISO, test definitions, results, and baseline inside the openQA
VM per run. Both VMs stay available for inspection. Stop them with
`./builder/stop.sh` and `./openqa/stop.sh` when finished.

## Installed-system health

Run the downstream job with the BUILD printed by a successful installation.
For example, replace the sample ID with the name under `output/openqa/runs/`.

```sh
./openqa/health.sh bootc-20261230T145507Z-MlUa4hxZ
```

This reuses the saved ISO, installation log and published disk. It starts
only the openQA VM. Each attempt stages the current test code separately,
so rerunning a check never rebuilds the OS or replaces the baseline.
The runner verifies the saved ISO against its checksum and the passing
installer job. It reads the single manifest digest from the ISO's
`/container/index.json` because packaging can change the Podman digest.
The guest checks the booted deployment against that digest and checks
both booted and configured image references against the local production
build. It does not initiate an upgrade or change the deployment.

openQA boots a private writable overlay offline. The scheduler checks the
baseline checksum before and after the job. A read-only CD carries
the contents of [bootc/data/](bootc/data/), including the [boot checks](bootc/data/check-boot.sh).
In a downstream Perl test, call `installed::login()` once to open the
administrator console and mount the CD, then use
`installed::command('bash /mnt/health.sh ...', 120)` for a noninteractive
command with a timeout in seconds. Each command runs in a subshell as
root and must exit zero. Use only public test data. Console commands and
output are recorded. No host SSH keys are copied to the guest.

Inspect the job's `serial0.txt` for bootc status, unit definitions, failed
units, selected journal entries and assertion results. For a failure
before login, inspect the screenshots, video and worker log. The host
keeps the test CD, manifest index and scheduler output in
`output/openqa/runs/<BUILD>/health-*/`. A 20-minute monitor timeout
leaves the job on the server.

## Flatpak remote repair and delivery

Use the BUILD from a passing offline installation. Each command runs on
its own writable overlay and verifies the baseline checksum afterwards.

```sh
./openqa/remotes.sh bootc-20261230T145507Z-MlUa4hxZ
./openqa/provisioning.sh bootc-20261230T145507Z-MlUa4hxZ
```

The first job stays offline. It exercises user and system remote repair
using the installed definition, signing keys and runtime filter. The second
job enables QEMU user networking and requires live Flathub. It temporarily
marks the guest connection unmetered, then uses a fresh system Flatpak
directory and delivery state under `/var/tmp` on the overlay. It installs
Apostrophe, checks its runtime and delivery record, removes the app and
runs delivery again. See the [assertion map](../tests/flatpak/README.md#automated-checks).

Inspect `serial0.txt` for the guest commands, remote settings and Flatpak
output. The job page also retains `autoinst-log.txt` and video. The host
keeps the checks CD and scheduler log in `output/openqa/runs/<BUILD>/`
under `remotes-*` or `provisioning-*`. Provisioning allows 30 minutes for
the guest check and 40 minutes for the host monitor.

## Signed Apostrophe runtime transition

Run the online job against a passing installation with live Flathub access.

```sh
./openqa/runtime.sh bootc-20261230T145507Z-MlUa4hxZ
```

The job boots a private overlay and uses an empty system Flatpak directory
under `/var/tmp` so the image's seeded runtime cannot satisfy the update.
The [update check](bootc/data/check-update.sh) records stable Apostrophe's
full ref, commit and runtime. It reads the same ref's live Flathub history
newest first, skipping the installed commit. It inspects each revision's own
runtime and downgrades to the first available signed revision using the same
architecture and a strictly lower numeric GNOME Platform branch. It removes
the newer runtime, verifies its absence and requests an ordinary update of
Apostrophe alone. The exact stable commit must return from system `flathub`
and its runtime from `flathub-runtimes`.

Inspect `serial0.txt` on the job page for candidate decisions, commit IDs,
runtime refs, post-removal inventory, transaction output and final origins.
The scheduler log and test CD remain in `output/openqa/runs/<BUILD>/runtime-*/`.
Check the log for the baseline checksum result. Discovery and downgrade have
15 minutes within the 28-minute guest check and 40-minute host monitor.

This requires live Flathub history, signed app content and both runtime
branches. A missing historical commit or absent runtime ref is logged and
skipped. Exhaustion means the available history offers no usable transition.
Inspect the skipped refs and Flathub availability. For network or timeout
errors check guest connectivity. Investigate signature and metadata errors
before retrying with verification enabled. If stable moved, rerun the command
above with the same BUILD to record a fresh target on a new overlay.

## Bazaar user installation

Run this online job with the BUILD from a passing offline installation.
It needs live Flathub for search metadata and downloads.

```sh
./openqa/bazaar.sh bootc-20261230T145507Z-MlUa4hxZ
```

On a private overlay the guest removes the seeded system Apostrophe and
checks that neither the system nor the desktop user has the app. The test
opens Bazaar, selects Search, types Apostrophe and clicks **Get** on the
matching result. On this image Get installs directly. The test waits for
**Open** without entering credentials or dismissing prompts. The console
then runs `flatpak info --user` as the desktop user and checks the system
app list separately. System Flathub must remain non-enumerated throughout
both console checks. The scheduler verifies the published disk checksum.

Inspect the job screenshots and video for the search field, result card
and Get to Open transition. If the job stalls, check for an authorization
dialog or a Flathub error. See `serial0.txt` for the removal, installed
ref and remote settings. The host retains the test CD and scheduler log
under `output/openqa/runs/<BUILD>/bazaar-*/`.

## Offline desktop acceptance

Run the desktop job independently with the BUILD from a passing installation.

```sh
./openqa/desktop.sh bootc-20261230T145507Z-MlUa4hxZ
```

The desktop and health jobs share the [installed disk runner](installed.sh).
Each boots a fresh offline overlay and verifies the published disk checksum.
The desktop job logs in through GDM and uses GNOME's Run Command dialog to
launch native Bazaar and the system installation of Apostrophe. Bazaar's
navigation controls must appear even if Flathub is unreachable.

The [desktop test](bootc/tests/installed_desktop.pm) types Markdown, switches
to rendered preview, saves `flatpak-offline.md` in the user's home directory,
closes the window and reopens the file. The openQA screenshots check the
source, rendered heading and paragraph, filename and reopened content.
The console then checks the Bazaar RPM, system Flatpak and its declared
runtime, and compares the saved bytes including the final newline.

Follow the results link to inspect each screenshot and the video. For a
failed command, inspect `serial0.txt` and `autoinst-log.txt`. The host keeps
the test CD and scheduler log in `output/openqa/runs/<BUILD>/desktop-*/`.

## Smoke job

`smoke.sh` schedules openQA's upstream `simple_boot` example scenario
through the local instance and waits for its result. It downloads that job's
`autoinst-log.txt` and requires the QEMU launch command to include
`-enable-kvm`. The wrapper fails if this evidence is missing. Use the job
path from the output with the host's forwarded port, e.g.
`http://127.0.0.1:1080/tests/1`. The job's result page
contains the test log, screenshots, video, serial output, and backend logs.
The UI's job detail page is the primary failure investigation entry point;
the container and VM logs are retained at `output/openqa/runtime/serial.log`,
`qemu.log`, and `smoke-job.txt`. Also inspect guest service logs with:

```sh
ssh -i output/openqa/runtime/id_ed25519 -p "${OPENQA_SSH_PORT:-2244}" openqa@127.0.0.1 \
  'sudo journalctl -u openqa.service --no-pager'
```

For failed or stalled jobs, open the job in the UI, inspect the failed test
module and its `autoinst-log.txt`, and download the job's `video.ogv`,
`serial0.txt`, and `backend.log`. Check KVM availability in the VM/container
and confirm the worker reports a KVM backend; a job that cannot use KVM is a
failure, not an accepted emulated run.

The test definitions are supplied by the upstream
[`os-autoinst-distri-example`](https://github.com/os-autoinst/os-autoinst-distri-example)
Git repository through the standard `CASEDIR` and `NEEDLES_DIR` job settings.
This keeps the job definition independent of this host and usable by another
openQA instance. The example distribution and container image are upstream
dependencies and are pulled at run time.

## Following the implementation

This directory owns the openQA VM's host scripts, configuration, and
container-side smoke script. The host scripts keep QEMU arguments visible:

- `prepare.sh` verifies the Fedora base and creates the VM disk and
  cloud-init setup CD-ROM. The public SSH key goes into that CD-ROM; its private
  counterpart stays on the host.
- `start.sh` starts QEMU, waits for SSH and cloud-init, then checks the
  web service. These are separate stages: a running VM can still be installing
  its packages. Calling start again checks the existing VM and retains its PID.
- `stop.sh` requests guest shutdown, waits, and falls back to SIGTERM.
  If QEMU still does not exit, stop reports failure and retains its PID file.
- `smoke.sh` sends `container/schedule-smoke.sh` through SSH into the
  container. Job settings are written in that file without nested shell quotes.
  The host wrapper saves both normal and error output and limits the run to an
  hour; a timeout stops monitoring but does not cancel a scheduled openQA job.

Shared host mechanics live in `scripts/lib/vm.sh`; the Fedora image pin and
verification live in `scripts/lib/fedora-cloud.sh`. The builder scripts use
the same helpers. See [`../CODING_STANDARDS.md`](../CODING_STANDARDS.md) for
the conventions used here.
