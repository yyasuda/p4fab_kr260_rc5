#!/usr/bin/env bash
set -euo pipefail

# Compatibility name for older callers. Keep one non-DFX implementation.
exec "$(dirname "$0")/install_five_port_runtime.sh" "$@"
