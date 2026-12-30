#!/usr/bin/env bash
# One pinned Fedora Cloud artifact for both dedicated VMs. Keep its identity
# together: upgrading the base means updating all three values as one change.
FEDORA_CLOUD_IMAGE=Fedora-Cloud-Base-Generic-44-1.7.x86_64.qcow2
FEDORA_CLOUD_URL="https://download.fedoraproject.org/pub/fedora/linux/releases/44/Cloud/x86_64/images/$FEDORA_CLOUD_IMAGE"
FEDORA_CLOUD_SHA256=28680fe5b371a5a82ebf43a31926e086a168e59949d03969c5093e7071f90b7f

# Argument: destination image path in an existing directory. Download if absent
# and verify both fresh and cached copies. Return nonzero on download/checksum
# failure. A .part file prevents interrupted downloads looking like usable bases.
fedora_cloud_fetch() {
    local image_path="$1"
    local partial_path="$image_path.part"

    if [[ ! -f "$image_path" ]]; then
        if ! curl --fail --location --retry 3 --connect-timeout 15 --max-time 1800 \
            --output "$partial_path" "$FEDORA_CLOUD_URL"; then
            printf 'Fedora Cloud download failed. Rerun preparation to retry.\n' >&2
            return 1
        fi
        if ! printf '%s  %s\n' "$FEDORA_CLOUD_SHA256" "$partial_path" | sha256sum --check --status; then
            rm -f "$partial_path"
            printf 'Downloaded Fedora Cloud checksum mismatch. Rerun preparation to download again.\n' >&2
            return 1
        fi
        if ! mv "$partial_path" "$image_path"; then
            printf 'Could not save Fedora Cloud image: %s. Check directory permissions and free space.\n' "$image_path" >&2
            return 1
        fi
    fi
    if ! printf '%s  %s\n' "$FEDORA_CLOUD_SHA256" "$image_path" | sha256sum --check --status; then
        printf 'Cached Fedora Cloud checksum mismatch: %s. Remove that file and rerun preparation.\n' "$image_path" >&2
        return 1
    fi
}
