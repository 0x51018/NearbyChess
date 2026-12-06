#!/bin/zsh
# Simulator build (no signing). Run on the Mac from the project directory.
set -eu
cd "$(dirname "$0")/../.."
/opt/homebrew/bin/cmake -S . -B build-sim -G Xcode -DCMAKE_OSX_SYSROOT=iphonesimulator > build-sim.log 2>&1 \
  || { echo "SIM_CONFIGURE_FAIL"; tail -30 build-sim.log; exit 1; }
if xcodebuild -quiet -project build-sim/NearbyChess.xcodeproj -scheme NearbyChess -configuration Debug \
     -destination 'generic/platform=iOS Simulator' -derivedDataPath build-sim/dd CODE_SIGNING_ALLOWED=NO build \
     >> build-sim.log 2>&1; then
  echo "SIM_BUILD_PASS"
  find build-sim -name NearbyChess.app -path '*iphonesimulator*' -type d | head -1
else
  echo "SIM_BUILD_FAIL"
  grep -E "error:|warning: .*concurren" build-sim.log | head -40
  exit 1
fi
