#!/bin/bash
# Sourced by os16_apps.sh (group "relaunch"). Install once, then start the app
# three times as fresh processes in the same container, the way a phone does
# on later launches after installation. Records whether each process stays
# alive, whether the loader saved per-app data in the container, and loader or
# compatibility messages. No taps, no UI dump, no self-test. App output other
# than loader and GPTCompat16 lines is not kept.
relaunch_app() (
mkdir -p "$W/raw"
UDID=$(xcrun simctl create t16r "iPhone 14" "$SIM_ID") || exit 1
trap 'xcrun simctl shutdown "$UDID" || true' EXIT
xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b > /dev/null || exit 1
xcrun simctl install "$UDID" "$APP_DIR" 2>&1 | tee "$R/install.txt" || exit 1
touch "$W/raw/launch-start"
START=$(date +%s)
ok=0
: > "$R/relaunch.txt"
for n in 1 2 3; do
  SIMCTL_CHILD_CC_BARE=1 SIMCTL_CHILD_CC_TAPS= SIMCTL_CHILD_CC_DUMP_AT=100000 \
    xcrun simctl launch --stdout="$PWD/$W/raw/stdout_$n.txt" --stderr="$PWD/$W/raw/stderr_$n.txt" \
    "$UDID" "$BUNDLE_ID" > "$W/raw/launch_$n.txt" 2>&1
  launched=$(sed -n 's/.*: *\([0-9][0-9]*\)$/\1/p' "$W/raw/launch_$n.txt" | tail -1)
  sleep "${WAIT:-30}"
  alive=$(pgrep -f "$process_pattern" | head -1)
  xcrun simctl io "$UDID" screenshot "$R/shot_$n.png" > /dev/null 2>&1
  echo "launch $n pid=${launched:-none} alive=${alive:-none}" | tee -a "$R/relaunch.txt"
  [[ -n "$launched" && "$launched" == "$alive" ]] && ok=$((ok + 1))
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" > /dev/null 2>&1
  sleep 3
done
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data 2>/dev/null)
# The loader may keep a per-app launch record in Library/Caches/com.apple.dyld.
{ echo "container dyld records:"; ls -la "$DATA/Library/Caches/com.apple.dyld" 2>&1 | sed 's/^/  /'; } > "$R/dyld_records.txt"
cp "$DATA"/Documents/GPTCompat16*.log "$R/" 2>/dev/null
launches=$(cat "$R"/GPTCompat16*.log 2>/dev/null | grep -c ' launch build=')
xcrun simctl spawn "$UDID" log show --start "$(date -r $((START-5)) '+%Y-%m-%d %H:%M:%S')" --style compact \
  --predicate "process == \"$EXE\"" 2>/dev/null \
  | grep -iE 'dyld|closure|unencodeable|Symbol not found|Library not loaded|\[GPTCompat16\] (fatal|missing|uncaught)' \
  | head -200 > "$R/log_dyld.txt"
for n in 1 2 3; do
  grep -hE 'dyld\[|Symbol not found|Library not loaded|unencodeable|\[GPTCompat16\] (fatal|missing|uncaught)' \
    "$W/raw/stderr_$n.txt" 2>/dev/null | sed "s/^/launch $n: /"
done > "$R/stderr_dyld.txt"
for f in ~/Library/Logs/DiagnosticReports/"$EXE"*.ips; do
  [[ -f "$f" && "$f" -nt "$W/raw/launch-start" ]] && python3 tools/ips_summary.py "$f" >> "$R/crash_summary.txt"
done
bad=$(cat "$R/log_dyld.txt" "$R/stderr_dyld.txt" | grep -ciE 'unencodeable|Symbol not found|Library not loaded|fatal')
echo "relaunch alive=$ok/3 compat_launch_lines=$launches loader_or_fatal_lines=$bad crash_reports=$( [[ -s $R/crash_summary.txt ]] && echo yes || echo no )" \
  | tee -a "$R/relaunch.txt"
(( ok == 3 && launches == 3 && bad == 0 )) && [[ ! -s "$R/crash_summary.txt" ]]
)
