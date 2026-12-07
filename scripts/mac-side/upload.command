#!/bin/zsh
# Export the signed archive and upload it to App Store Connect (internal TestFlight).
set -u
project_dir="$HOME/Projects/NearbyChess"
private_dir="$HOME/Private/NearbyChess"
key_dir="$HOME/Private/testflight-smoke"
result="$private_dir/upload-result.txt"
fail() { print "TESTFLIGHT_UPLOAD_FAIL: $1" | tee "$result"; exit 1 }

build="$(grep -E '^set\(APP_BUILD' "$project_dir/CMakeLists.txt" | grep -oE '[0-9]+')"
archive="$private_dir/NearbyChess-b$build.xcarchive"
[[ -d "$archive/Products/Applications/NearbyChess.app" ]] || fail "signed archive for build $build is missing"

key_paths=("$key_dir"/AuthKey_*.p8(N))
(( ${#key_paths} == 1 )) || fail "expected exactly one API key file"
key_path="$key_paths[1]"
key_id="${${key_path:t:r}#AuthKey_}"
issuer_id="$(cat "$key_dir/issuer-id.txt")"

rm -rf "$private_dir/export-b$build"
xcodebuild -quiet -allowProvisioningUpdates \
  -authenticationKeyPath "$key_path" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer_id" \
  -exportArchive -archivePath "$archive" \
  -exportOptionsPlist "$project_dir/scripts/mac-side/ExportOptions.plist" \
  -exportPath "$private_dir/export-b$build" > "$private_dir/upload-b$build.log" 2>&1 \
  || fail "export/upload step; see upload-b$build.log"
print "TESTFLIGHT_UPLOAD_SUBMITTED build $build" | tee "$result"

# Housekeeping: Xcode leaves ~150 MB of distribution temp files per upload; the export copy isn't needed
# once uploaded; keep only the two newest archives.
setopt null_glob
rm -rf "$(getconf DARWIN_USER_TEMP_DIR)"/XcodeDistPipeline.* "$(getconf DARWIN_USER_TEMP_DIR)"/*.xcdistributionlogs
rm -rf "$private_dir/export-b$build"
old_archives=("$private_dir"/NearbyChess-b*.xcarchive(Nom[3,-1]))
(( ${#old_archives} )) && rm -rf "${old_archives[@]}"
