#!/usr/bin/env bash
# Run ./openqa/runtime.sh BUILD after install.sh with the saved ISO and openQA VM.
# Keep logs under the build directory and discard the guest overlay.
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/installed.sh" runtime "${1:?usage: ./openqa/runtime.sh BUILD}"
