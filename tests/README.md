# Local tests

This directory contains offline regression tests and coverage documentation.
The [guest helpers](../openqa/bootc/data/) run inside openQA.

Run `./scripts/test.sh` after [preparing both VMs](../openqa/README.md#full-local-suite).
The [coverage map](coverage.md) links production ISO assertions to openQA
jobs and records the first full run. See the [Flatpak tests](flatpak/README.md)
for offline Python checks and additional manual workflows.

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
changes to the published disk. The suite test exercises both a clean run
and a downstream failure, checking that all scenarios use one installation
and that later successes cannot mask an earlier failure.

For the shell files changed by the shared-VM refactor:

```sh
files=(
    scripts/lib/*.sh
    builder/*.sh builder/guest/*.sh
    openqa/*.sh openqa/container/*.sh
    scripts/test.sh
)
for file in "${files[@]}"; do
    bash -n "$file"
done
shellcheck -x "${files[@]}"
shfmt -d -i 4 -ci "${files[@]}"
```

Run these commands in Bash with ShellCheck and shfmt installed. The coding
conventions are in [`../CODING_STANDARDS.md`](../CODING_STANDARDS.md).
