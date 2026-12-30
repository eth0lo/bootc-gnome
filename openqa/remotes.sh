#!/usr/bin/env bash
# Run ./openqa/remotes.sh BUILD after install.sh with the saved ISO and openQA VM.
# Keep logs under the build directory and discard the guest overlay.
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/installed.sh" remotes "${1:?usage: ./openqa/remotes.sh BUILD}"
