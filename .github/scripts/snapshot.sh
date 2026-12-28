#!/bin/bash
set -euo pipefail
xcrun simctl list devices available -j > "$RUNNER_TEMP/devices.json"
DEVICE_ID=$(python3 - "$RUNNER_TEMP/devices.json" <<'PY'
import json,sys
j=json.load(open(sys.argv[1])); candidates=[]
for runtime,devices in j['devices'].items():
 if 'iOS-26' not in runtime: continue
 for d in devices:
  if d.get('isAvailable') and 'iPad' in d['name']:
   candidates.append((0 if 'Air 11' in d['name'] else 1 if '11-inch' in d['name'] else 2,d['udid']))
assert candidates,'iOS 26 iPad simulator unavailable'
print(sorted(candidates)[0][1])
PY
)
xcrun simctl boot "$DEVICE_ID" || true
xcrun simctl bootstatus "$DEVICE_ID" -b
xcrun simctl status_bar "$DEVICE_ID" override --time '18:01' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
xcodebuild -project Orbit.xcodeproj -scheme Orbit -configuration Debug -sdk iphonesimulator -destination "id=$DEVICE_ID" -derivedDataPath .sim CODE_SIGNING_ALLOWED=NO build > "$RUNNER_TEMP/simulator-build.log" 2>&1 || { tail -80 "$RUNNER_TEMP/simulator-build.log"; exit 1; }
xcrun simctl install "$DEVICE_ID" .sim/Build/Products/Debug-iphonesimulator/Orbit.app
xcrun simctl launch "$DEVICE_ID" app.local.orbit.ipad --snapshot-snowflake
sleep 6
mkdir -p snapshots
xcrun simctl io "$DEVICE_ID" screenshot snapshots/Orbit-0.2.11-snowflake.png
