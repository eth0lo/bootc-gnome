#!/usr/bin/env bash
# Run ./scripts/test.sh after preparing both VMs (see openqa/README.md).
# Requires KVM and live Flathub. Keeps fresh artifacts, results and logs
# under output/openqa/runs/ and in the reused openQA VM.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
exec ./openqa/install.sh --suite
