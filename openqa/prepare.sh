#!/usr/bin/env bash
# Prepare the dedicated Fedora VM for the local openQA service and worker.
# Run from any folder: ./openqa/prepare.sh
# Requires curl, qemu-img, xorriso, ssh-keygen, Python 3, sha256sum, ps, and
# host KVM access. Runs as your normal user without host sudo.
# Downloads the pinned Fedora base, then reuses it, the VM disk, and SSH key
# under output/openqa/. Stop the VM before preparing it again.
set -euo pipefail
umask 077

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/vm.sh
source "$repo_root/scripts/lib/vm.sh"
# shellcheck source=scripts/lib/fedora-cloud.sh
source "$repo_root/scripts/lib/fedora-cloud.sh"
vm_dir="$repo_root/output/openqa"
runtime_dir="$vm_dir/runtime"
seed_dir="$vm_dir/seed"
base_dir="$vm_dir/base"
disk="$vm_dir/disk.qcow2"
base="$base_dir/$FEDORA_CLOUD_IMAGE"

vm_require_tools curl qemu-img xorriso ssh-keygen python3 sha256sum ps
vm_require_kvm
mkdir -p "$base_dir" "$runtime_dir" "$seed_dir"

# QEMU may be writing to the disk or reading the seed while the VM runs.
if vm_is_running "$runtime_dir/qemu.pid" bootc-openqa; then
    printf 'openQA VM is running. Run ./openqa/stop.sh before preparing it.\n' >&2
    exit 1
fi
fedora_cloud_fetch "$base"

# This disk stores the VM's changes separately from the unchanged Fedora base.
# The backing image must stay at this path for the VM disk to remain usable.
if [[ ! -f "$disk" ]]; then
    qemu-img create -f qcow2 -F qcow2 -b "$base" "$disk" 100G
    # A replacement disk gets a new server identity, even on the same SSH port.
    rm -f "$runtime_dir/known_hosts"
fi
if [[ ! -f "$runtime_dir/id_ed25519" ]]; then
    ssh-keygen -q -t ed25519 -N '' -C bootc-gnome-openqa -f "$runtime_dir/id_ed25519"
fi

# Cloud-init reads this seed on first boot to create the guest account and
# install its tools. The private key stays on the host; only the public key
# goes into the seed. JSON string quoting also produces a valid YAML string.
python3 - "$repo_root/openqa/cloud-init.yaml" "$seed_dir/user-data" "$runtime_dir/id_ed25519.pub" <<'PY'
import json
import pathlib
import sys

template_path, output_path, public_key_path = map(pathlib.Path, sys.argv[1:])
template = template_path.read_text()
public_key = public_key_path.read_text().strip()
token = "@@OPENQA_SSH_PUBLIC_KEY@@"
if template.count(token) != 1:
    raise SystemExit(f"Cloud-init template must contain exactly one {token} placeholder")
if not public_key.startswith(("ssh-ed25519 ", "ssh-rsa ", "ecdsa-sha2-")):
    raise SystemExit("Generated SSH public key has an unsupported format")
output_path.write_text(template.replace(token, json.dumps(public_key)))
PY

# Keeping the instance ID stable avoids repeating first-boot setup on restarts.
printf 'instance-id: bootc-gnome-openqa\nlocal-hostname: bootc-openqa\n' >"$seed_dir/meta-data"
# The cidata label is how cloud-init discovers the seed CD-ROM automatically.
xorriso -as mkisofs -quiet -output "$vm_dir/cloud-init.iso.tmp" -volid cidata -joliet -rock "$seed_dir"
mv "$vm_dir/cloud-init.iso.tmp" "$vm_dir/cloud-init.iso"
printf 'Prepared openQA VM disk: %s\nNext: ./openqa/start.sh\n' "$disk"
