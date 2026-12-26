#!/bin/bash
# Source with SIM_RUNTIME=16.2 (or 20C52). Only ensure_sim_runtime downloads.
case "${SIM_RUNTIME:-16.4}" in
  16.0|20A360) SIM_VERSION=16.0; SIM_BUILD=20A360 ;;
  16.1|20B72)  SIM_VERSION=16.1; SIM_BUILD=20B72 ;;
  16.2|20C52)  SIM_VERSION=16.2; SIM_BUILD=20C52 ;;
  16.3|20D47)  SIM_VERSION=16.3; SIM_BUILD=20D47 ;;
  16.4|20E247) SIM_VERSION=16.4; SIM_BUILD=20E247 ;;
  *) echo "Unsupported iOS runtime: $SIM_RUNTIME" >&2; return 2 ;;
esac
SIM_ID="com.apple.CoreSimulator.SimRuntime.iOS-${SIM_VERSION/./-}"

sim_runtime_root() {
  xcrun simctl list runtimes -j | python3 -c '
import json, sys
from pathlib import Path
for item in json.load(sys.stdin)["runtimes"]:
    if (item["identifier"] != sys.argv[1] or not item.get("isAvailable")
            or item.get("buildversion") != sys.argv[2]):
        continue
    for root in (item.get("runtimeRoot"),
                 Path(item.get("bundlePath", "")) / "Contents/Resources/RuntimeRoot"):
        if root and Path(root).is_absolute() and (Path(root) / "System/Library").is_dir():
            print(root)
            sys.exit(0)
sys.exit(1)
' "$SIM_ID" "$SIM_BUILD"
}

require_sim_runtime() {
  # Registration may lag a successful xcodebuild by several seconds.
  local attempt
  for ((attempt=0; attempt<18; attempt++)); do
    if SIM_ROOT=$(sim_runtime_root); then
      echo "iOS $SIM_VERSION ($SIM_BUILD) $SIM_ID $SIM_ROOT"
      return 0
    fi
    sleep 5
  done
  echo "Runtime unavailable: iOS $SIM_VERSION ($SIM_BUILD)" >&2
  xcrun simctl list runtimes >&2
  return 1
}

ensure_sim_runtime() {
  if ! SIM_ROOT=$(sim_runtime_root); then
    echo "Installing iOS $SIM_VERSION ($SIM_BUILD)"
    xcodebuild -downloadPlatform iOS -buildVersion "$SIM_BUILD" || return 1
  fi
  require_sim_runtime
}
