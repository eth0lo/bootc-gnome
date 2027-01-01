#!/usr/bin/env bash
# Inside the local openQA container, invoked by openqa/install.sh with a
# build ID, ISO checksum and Podman digest. Requires staged tests and ISO, openqa-cli and jq.
# Retains job results and publishes the installed disk only on success.
set -euo pipefail

build="${1:?missing build ID}"
iso_hash="${2:?missing ISO checksum}"
image_digest="${3:?missing image digest}"
share=/var/lib/openqa/share
tests="$share/tests/$build"
disk="$build.qcow2"
monitor="$tests/monitor.log"
printf '%s  %s\n' "$iso_hash" "$share/factory/iso/$build.iso" | sha256sum --check

openqa-cli schedule --monitor --poll-interval 5 \
    "SCENARIO_DEFINITIONS_YAML_FILE=$tests/scenario.yaml" \
    DISTRI=bootc VERSION=44 FLAVOR=ISO ARCH=x86_64 TEST=offline_install _GROUP_ID=0 \
    "BUILD=$build" "ISO=$build.iso" "PUBLISH_HDD_1=$disk" \
    "ISO_SHA256=$iso_hash" "IMAGE_DIGEST=$image_digest" \
    "CASEDIR=$tests" PRODUCTDIR=. "NEEDLES_DIR=$tests/needles" \
    OFFLINE_SUT=1 UEFI=1 QEMU_VIDEO_DEVICE=virtio-vga XRES=1280 YRES=800 \
    QEMUCPU=host QEMUCPUS=4 QEMURAM=6144 HDDMODEL=virtio-blk HDDSIZEGB=40 |
    tee "$monitor"

job_id="$(sed -nE 's#^ - https?://[^/]+/tests/([0-9]+)$#\1#p' "$monitor")"
if [[ ! "$job_id" =~ ^[0-9]+$ ]]; then
    printf 'Expected one installation job. Inspect %s\n' "$monitor" >&2
    exit 1
fi
if ! curl -fsS --max-time 30 "http://localhost/api/v1/jobs/$job_id" | jq -e '.job.result == "passed"' >/dev/null ||
    [[ ! -s "$share/factory/hdd/$disk" ]]; then
    printf 'No passing job with a published disk. Inspect /tests/%s\n' "$job_id" >&2
    exit 1
fi
# Verify what the worker launched in addition to the requested job settings.
curl -fsS --max-time 60 "http://localhost/tests/$job_id/file/autoinst-log.txt" -o "$tests/worker.log"
launch="$(grep -E 'starting: [^ ]*/qemu-system-x86_64 ' "$tests/worker.log")"
if [[ "$launch" != *' -net none '* || "$launch" == *' -netdev '* || "$launch" != *' -enable-kvm '* ]]; then
    printf 'Cannot confirm an offline KVM guest. Inspect /tests/%s/file/autoinst-log.txt\n' "$job_id" >&2
    exit 1
fi
printf 'Installed baseline for /tests/%s: HDD_1=%s\n' "$job_id" "$disk"
