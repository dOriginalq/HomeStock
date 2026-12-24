#!/usr/bin/env bash
# Installs the release APK on a running emulator and fails if it crashes.
set -euo pipefail
apk="$1"
app=com.homestock.homestock
adb install "$apk"
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
sleep 25
adb exec-out screencap -p > launch.png
adb logcat -d > launch.log
if [ -z "$(adb shell pidof "$app" | tr -d '\r')" ]; then
  echo "The app is not running 25 s after launch."
  grep -A 40 "FATAL EXCEPTION" launch.log || tail -n 100 launch.log
  exit 1
fi
if grep -E "FATAL EXCEPTION|E/flutter|E flutter" launch.log; then
  echo "The app reported an error."
  exit 1
fi
echo "HomeStock launched and stayed running."
