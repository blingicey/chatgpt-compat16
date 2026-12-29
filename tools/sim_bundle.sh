#!/bin/bash
# Shared by sim_run.sh and ref_run.sh after selecting a validated profile.
# Keep APP as the profile name throughout, including in child Python processes.
APP_DIR="$W/x/Payload/$BUNDLE"
GH_TOKEN="${ASSETS_TOKEN:-${GH_TOKEN:-}}" gh release download "$ASSET_TAG" -R "${ASSETS_REPO:-blingicey/chatgpt-compat16-assets}" \
  -p orig.ipa -D "$W" || { echo "cannot fetch orig.ipa (ASSETS_TOKEN secret missing?)"; exit 1; }
omit=("Payload/$BUNDLE/Watch/*")
for fw in $OMIT_FRAMEWORKS; do omit+=("Payload/$BUNDLE/Frameworks/$fw/*"); done
unzip -q "$W/orig.ipa" -d "$W/x" -x "${omit[@]}" || exit 1
python3 tools/compat_plist.py --app "$APP" --check "$APP_DIR/Info.plist" || exit 1
read -r -a targets <<< "$BINARIES"
# These optional diagnostics inspect the ChatGPT frameworks only.
cgf=
image_names=()
for kv in "${targets[@]}"; do
  f="$APP_DIR/${kv#*=}"
  [[ -f "$f" ]] || { echo "Missing target ${kv%%=*}" >&2; exit 1; }
  image_names+=(-e "/${kv#*=}")
  if [[ "$APP_ID" == chatgpt* && "${kv%%=*}" == CGF ]]; then cgf=$f; fi
done
process_pattern=$(python3 -c 'import re,sys; print(re.escape("/" + sys.argv[1]) + "$")' "$BUNDLE/$EXE") || exit 1

# Keep the historical shared group for ChatGPT. Other products have no
# assumed group; sim_run.sh can request existing entitlement keys separately.
python3 - "$W/sim_ent.plist" "$APP_ID" "$BUNDLE_ID" "${resigned:-0}" <<'PY' || exit 1
import plistlib, sys
groups = {}
# Signed again: a group of its own, which is also what gives it a keychain, and none of the app's.
if sys.argv[2].startswith("chatgpt") or sys.argv[4] == "1":
    groups["com.apple.security.application-groups"] = ["group." + sys.argv[3]]
with open(sys.argv[1], "wb") as f:
    plistlib.dump(groups, f)
PY
