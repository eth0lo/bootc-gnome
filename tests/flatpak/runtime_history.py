"""Find and install a signed predecessor in check-update.sh's scratch installation."""

import re
import subprocess
import sys


class Pruned(Exception):
    """The requested historical object or runtime is no longer available."""


def flatpak(command, *args, missing=None):
    cmd = ["flatpak", command, "--system", *args]
    print("+", *cmd, file=sys.stderr, flush=True)
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.stderr:
        print(result.stderr, file=sys.stderr, end="")
    if command == "update" or result.returncode:
        print(result.stdout, file=sys.stderr, end="")
    if result.returncode:
        error = result.stderr.strip()
        if missing and error == missing:
            raise Pruned(error)
        raise RuntimeError(f"{command} failed ({result.returncode}): {error}")
    return result.stdout.strip()


def branch(runtime, arch):
    match = re.fullmatch(r"org\.gnome\.Platform/([^/]+)/([0-9]+)", runtime)
    if match and match[1] == arch:
        return int(match[2])
    if not re.fullmatch(r"[^/\s]+/[^/\s]+/[^/\s]+", runtime):
        raise RuntimeError(f"Unreadable runtime metadata: {runtime!r}")
    return None


def require_target(expected, actual):
    if actual != expected:
        raise RuntimeError(f"Stable changed from {expected} to {actual}. Rerun the job.")


def downgrade(ref, target, runtime):
    arch = ref.split("/")[2]
    current = branch(runtime, arch)
    if current is None:
        raise RuntimeError(f"Expected a numeric GNOME Platform branch for {arch}: {runtime}")
    history = flatpak("remote-info", "--log", "--show-commit", "flathub", ref).splitlines()
    if not history or not all(re.fullmatch("[0-9a-f]{64}", item) for item in history):
        raise RuntimeError("Unreadable Flathub commit history")
    require_target(target, history[0])

    for commit in history[1:]:
        print(f"Checking {commit}", file=sys.stderr)
        try:
            # Query the commit itself. The remote summary describes only today's stable.
            fields = flatpak(
                "remote-info", f"--commit={commit}", "--show-ref", "--show-commit",
                "--show-runtime", "flathub", ref, missing="error: Server returned status 404",
            ).split()
            if len(fields) != 3 or fields[1] != commit:
                raise RuntimeError(f"Unreadable or mismatched metadata for {commit}: {fields}")
            candidate, _, older = fields
            number = branch(older, arch)
            if candidate != ref or number is None or number >= current:
                print(f"Skipping {candidate} {older}: incompatible or not older", file=sys.stderr)
                continue
            dependency = f"runtime/{older}"
            found = flatpak(
                "remote-info", "--show-ref", "flathub-runtimes", dependency,
                missing=f"error: No such ref '{dependency}' in remote flathub-runtimes",
            )
            if found != dependency:
                raise RuntimeError(f"Unexpected runtime ref: {found!r}")
        except Pruned as error:
            print(f"Skipping pruned candidate {commit}: {error}", file=sys.stderr)
            continue

        # A failed transaction can leave partial state. Never retry a signature
        # or download error as if it were evidence of a pruned revision.
        flatpak("update", "--assumeyes", "--noninteractive", f"--commit={commit}", ref)
        print(f"Selected {commit} {older}", file=sys.stderr)
        return commit, older
    raise RuntimeError(f"History exhausted: no available lower GNOME runtime for {ref} ({runtime})")


if __name__ == "__main__":
    try:
        print(*downgrade(*sys.argv[1:]))
    except RuntimeError as error:
        sys.exit(f"FAIL: {error}")
