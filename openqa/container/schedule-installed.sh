#!/usr/bin/env bash
# Invoked by openqa/installed.sh inside the container with BUILD, attempt name,
# install job ID, ISO hash, deployment digest and scenario. Needs openqa-cli and jq.
# Keeps results and checks the published disk remains byte-for-byte unchanged.
set -euo pipefail

build="$1"
name="$2"
job="$3"
iso_hash="$4"
digest="$5"
scenario="$6"
network=(OFFLINE_SUT=1)
if [[ "$scenario" == provisioning || "$scenario" == runtime || "$scenario" == bazaar ]]; then
    network=(NICTYPE=user)
fi
share=/var/lib/openqa/share
tests="$share/tests/$name"
disk="$build.qcow2"
curl -fsS --max-time 30 "http://localhost/api/v1/jobs/$job" |
    jq -e --arg build "$build" --arg disk "$disk" --arg hash "$iso_hash" '
        .job.result == "passed" and (.job.settings |
        .TEST == "offline_install" and .BUILD == $build and
        .PUBLISH_HDD_1 == $disk and .ISO_SHA256 == $hash)' >/dev/null

sha256sum "$share/factory/hdd/$disk" >"$tests/baseline.sha256"
monitor_status=0
openqa-cli schedule --monitor --poll-interval 5 \
    "SCENARIO_DEFINITIONS_YAML_FILE=$tests/scenario.yaml" \
    DISTRI=bootc VERSION=44 FLAVOR=ISO ARCH=x86_64 "TEST=installed_$scenario" _GROUP_ID=0 \
    "BUILD=$build" "ISO=$name.iso" "HDD_1=$disk" BOOTFROM=c \
    "ISO_IMAGE_DIGEST=$digest" "INSTALL_JOB=$job" \
    "CASEDIR=$tests" PRODUCTDIR=. "NEEDLES_DIR=$tests/needles" \
    "${network[@]}" UEFI=1 QEMU_VIDEO_DEVICE=virtio-vga XRES=1280 YRES=800 \
    QEMUCPU=host QEMUCPUS=4 QEMURAM=6144 HDDMODEL=virtio-blk |
    tee "$tests/monitor.log" || monitor_status=$?
sha256sum --check "$tests/baseline.sha256"
if ((monitor_status != 0)); then
    printf 'Installed job failed. Inspect the job above and its serial0.txt.\n' >&2
    exit "$monitor_status"
fi

test_job="$(sed -nE 's#^ - https?://[^/]+/tests/([0-9]+)$#\1#p' "$tests/monitor.log")"
if [[ ! "$test_job" =~ ^[0-9]+$ ]] ||
    ! curl -fsS --max-time 30 "http://localhost/api/v1/jobs/$test_job" |
    jq -e '.job.result == "passed"' >/dev/null; then
    printf 'Expected one passing installed job. Inspect %s/monitor.log\n' "$tests" >&2
    exit 1
fi
printf '%s checks passed for %s in /tests/%s. Baseline unchanged.\n' "$scenario" "$build" "$test_job"
