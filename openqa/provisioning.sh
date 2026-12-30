#!/usr/bin/env bash
# Run ./openqa/provisioning.sh BUILD after install.sh with the saved ISO and openQA VM.
# Keep logs under the build directory and discard the guest overlay.
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/installed.sh" provisioning "${1:?usage: ./openqa/provisioning.sh BUILD}"
