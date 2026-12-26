#!/bin/bash
# After install on a fresh simulator, before any regular launch.
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 tools/library_metadata.py "$1" "$2"
