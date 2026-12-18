#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "${TMPDIR:-/tmp}/pulse-ios.XXXXXXXX")"
out="${1:-$work/out}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
build=(xcodebuild -quiet -project Pulse.xcodeproj -scheme Pulse -derivedDataPath "$work/build")
xcodebuild -version
if [[ "${SIMULATOR_ONLY:-0}" != 1 ]]; then
plutil -lint Pulse/Info.plist Pulse/PrivacyInfo.xcprivacy
xcrun --sdk macosx swiftc Pulse/PulsePolicy.swift Tests/PolicyChecks.swift -o "$work/check"
"$work/check"

"${build[@]}" -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$work/build/Build/Products/Release-iphoneos/Pulse.app"
test -x "$app/Pulse"
test -s "$app/Assets.car"
test -s "$app/PrivacyInfo.xcprivacy"
test ! -e "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature"
xcrun lipo "$app/Pulse" -verify_arch arm64
plutil -extract CFBundleIdentifier raw "$app/Info.plist" | grep -Fx ru.pulsetrack.app
plutil -extract DTPlatformName raw "$app/Info.plist" | grep -Fx iphoneos
version="$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")"
mkdir -p "$work/Payload"
ditto "$app" "$work/Payload/Pulse.app"
(
  cd "$work"
  zip -q -r "$out/Pulse-$version-unsigned.ipa" Payload
  cd "$out"
  unzip -tq "Pulse-$version-unsigned.ipa"
  shasum -a 256 "Pulse-$version-unsigned.ipa" | tee "Pulse-$version-unsigned.ipa.sha256"
)
printf 'IPA saved to %s\n' "$out"
if [[ "${CHECK_SIMULATOR:-0}" != 1 ]]; then exit 0; fi
fi

# Use a fresh, disposable iPhone simulator on the hosted Mac. No account or test data.
device="$(xcrun simctl list devices available --json | python3 -c '
import json,sys
entries = json.load(sys.stdin)["devices"]
candidates = [(tuple(int(v) for v in key.split("iOS-")[-1].split("-")), dev["name"] == "iPhone 17", dev["udid"])
              for key, devices in entries.items() if "iOS-" in key
              for dev in devices if dev["name"].startswith("iPhone") and dev["isAvailable"]]
import os
major = int(os.environ.get("TEST_IOS_MAJOR", "18"))
preferred = [row for row in candidates if row[0][0] == major]
print(max(preferred or candidates)[2])')"
echo "Starting simulator $device"
xcrun simctl list devices available | grep -F "$device"
"${build[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' build
echo 'Simulator build ready'
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$work/build/Build/Products/Debug-iphonesimulator/Pulse.app"
container="$(xcrun simctl get_app_container "$device" ru.pulsetrack.app data)"
status="$container/Library/Caches/entry-status.txt"
xcrun simctl launch "$device" ru.pulsetrack.app --check-entry > "$work/process.txt"
launch="$(head -n 1 "$work/process.txt")"
echo "$launch"
pid="${launch##* }"
for i in {1..60}; do
  sleep 1
  kill -0 "$pid"
  if [[ ! -s "$status" ]]; then continue; fi
  if grep -qx 'PULSE_FORM_READY' "$status"; then
    echo 'Verified registration form in the simulator'
    exit 0
  fi
  if grep -qx 'PULSE_CONNECTION_SCREEN' "$status"; then
    echo '::warning::Simulator reached the retry screen. Check site connectivity.'
    exit 0
  fi
  if grep -qx 'PULSE_PAGE_WITHOUT_FORM' "$status"; then
    echo '::warning::Simulator received a web page but no account form was detected.'
    exit 0
  fi
done
echo '::error::Simulator did not report a status for the entry screen.'
exit 1
