# Shell coding standards

Our scripts should be understandable to someone who can read basic shell but
does not yet know Linux internals. Prefer an obvious sequence of operations over
short code. These rules apply to new shell code and to code being changed;
existing scripts can adopt them incrementally.

## Explain the workflow

- Begin executable scripts with their purpose, an invocation example,
  prerequisites, outputs, and whether they create, reuse, or remove state.
- Distinguish commands on the host, in a VM, and in a container. Explain a new
  Linux-specific concept at its first important use.
- Comment on **why** a decision exists, not on what the next command literally
  does. Keep explanations next to the decision. Do not repeat manuals or make
  promises the code does not check.

```bash
# Firmware settings change as the VM runs. Give this VM its own writable
# copy while keeping the system-provided firmware template untouched.
if [[ ! -f "$runtime_dir/OVMF_VARS.fd" ]]; then
    cp "$firmware_vars" "$runtime_dir/OVMF_VARS.fd"
fi
```

## Keep control flow visible

- Use Bash explicitly (`#!/usr/bin/env bash`) and `set -euo pipefail` in entry
  points. Sourced libraries define functions/constants without changing the
  caller's shell options, traps, working directory, or files at source time.
- Use four-space indentation and expanded `if`, `for`, and `case` blocks.
  Avoid multiple operations on one line and compressed error branches.
- Use descriptive `snake_case` names. Include units: `memory_mb`,
  `shutdown_timeout_seconds`. Reserve uppercase names for environment settings
  and shared constants.
- Functions should perform one recognizable task. Use `local` variables and
  document arguments, output, return status, and any modified caller state.
- Keep short scripts linear. Use functions to name complex steps or share real
  behavior, rather than wrapping every command.
- Check expected failures explicitly. `set -e` is a backstop, not an error
  handling strategy; its behavior changes in conditionals and pipelines.
- Limit ignored errors to understood cases and explain them. Cleanup must
  preserve the original failure status.

## Use shell safely and plainly

- Quote expansions unless shell splitting is intentional and explained.
- Store command arguments in arrays, not space-separated strings. Prefer
  passing remote scripts over standard input to layers of nested shell quotes.
- Use `printf` for messages and `command -v` for executable discovery.
- Report errors on stderr with the failed operation, a next step, and relevant
  log paths. Return nonzero when the requested operation did not succeed.
- Bound network operations and readiness checks. Distinguish a running process,
  an SSH connection, and a fully provisioned service.
- Before acting on a saved process ID, verify that it still identifies our VM.
  A PID file alone is not proof: Linux reuses process IDs.

## Share mechanics, preserve readable entry points

- Feature directories own their workflows and configuration: `builder/` owns
  the builder VM, and `openqa/` owns the openQA VM. Put host entry points at the
  feature root and guest/container scripts in explicitly named subdirectories.
- Reserve root `scripts/` entry points for repository-wide operations such as
  building images or running the desktop boot test.
- Put narrowly scoped shared functions under `scripts/lib/`. Pass their inputs
  explicitly; avoid dependencies on a caller's incidental variables.
- Keep VM-specific configuration, QEMU arguments, and readiness policy visible
  in their entry points. Avoid a configurable framework for a handful of scripts.
- Keep pinned artifact names, URLs, and checksums together in one definition.
- Store longer guest-side operations as readable scripts when nested quoting
  obscures which shell interprets a command.

## Verification

- Run `bash -n` on changed shell files.
- Run ShellCheck with sourced-file checking (`shellcheck -x`) and format with
  `shfmt -i 4 -ci`. Do not suppress findings without explaining why.
- Add focused behavioral tests for shared lifecycle logic: repeated start,
  stale/unrelated PIDs, firmware discovery, and shutdown outcomes. Use fake
  external commands so these checks need neither KVM nor a downloaded image.
- For VM changes, also exercise the affected workflow on a suitable host.
  Report when that environment is unavailable; static checks do not prove a
  guest boots successfully.

Formatting and static analysis catch mechanical mistakes. Readability review
must still ask whether a newcomer can follow the workflow and understand its
important decisions.
