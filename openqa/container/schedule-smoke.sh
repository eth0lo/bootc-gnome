#!/usr/bin/env bash
# Runs INSIDE the openQA container, sent over SSH by openqa/smoke.sh.
# Requires curl and openqa-cli in that container. Downloads the upstream
# example scenario, schedules it on this instance, and monitors its result.
# Job data belongs to the openQA installation; temporary files are removed on exit.
set -euo pipefail

scenario_url=https://raw.githubusercontent.com/os-autoinst/os-autoinst-distri-example/main/scenario-definitions.yaml
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
scenario_file="$work_dir/scenario-definitions.yaml"
curl --fail --silent --show-error --location --max-time 120 --output "$scenario_file" "$scenario_url"
# The web service reads this public definition as a different user.
chmod 711 "$work_dir"
chmod 644 "$scenario_file"

# These are standard openQA job settings, not paths on this repository's host.
# CASEDIR fetches the portable upstream tests; NEEDLES_DIR locates the images
# used to recognize guest screens. openQA expands %%CASEDIR%%, not this shell.
openqa-cli schedule --monitor \
    "SCENARIO_DEFINITIONS_YAML_FILE=$scenario_file" \
    DISTRI=example \
    VERSION=0 \
    FLAVOR=DVD \
    ARCH=x86_64 \
    TEST=simple_boot \
    _GROUP_ID=0 \
    BUILD=bootc-gnome-smoke \
    CASEDIR=https://github.com/os-autoinst/os-autoinst-distri-example.git \
    PRODUCTDIR=. \
    NEEDLES_DIR=%%CASEDIR%%/needles | tee "$work_dir/monitor.log"

# A passing example alone could be running under software emulation. Check the
# exact job's QEMU invocation. -enable-kvm requires KVM and has no TCG fallback.
job_id="$(sed -nE 's#^ - https?://[^/]+/tests/([0-9]+)$#\1#p' "$work_dir/monitor.log")"
if [[ ! "$job_id" =~ ^[0-9]+$ ]]; then
    printf 'Expected one job URL in the openQA monitor output. Inspect smoke-job.txt.\n' >&2
    exit 1
fi
printf 'Inspect /tests/%s in the local openQA UI.\n' "$job_id"
curl --fail --silent --show-error --max-time 60 \
    "http://localhost/tests/$job_id/file/autoinst-log.txt" -o "$work_dir/backend.log"
if ! grep -Eq 'starting: [^ ]*/qemu-system-x86_64 .* -enable-kvm( |$)' "$work_dir/backend.log"; then
    printf 'Cannot confirm nested KVM. Inspect job %s autoinst-log.txt for the QEMU command.\n' "$job_id" >&2
    exit 1
fi
printf 'Job %s started qemu-system-x86_64 with -enable-kvm.\n' "$job_id"
