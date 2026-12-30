#!/usr/bin/env bash
# Run ./openqa/health.sh BUILD after install.sh with the saved ISO and openQA VM.
# Keep logs under the build directory and discard the guest overlay.
set -euo pipefail

exec "$(dirname "${BASH_SOURCE[0]}")/installed.sh" health "${1:?usage: ./openqa/health.sh BUILD}"
