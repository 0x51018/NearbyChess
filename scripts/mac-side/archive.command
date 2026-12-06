#!/bin/zsh
# Signed App Store archive. Run in a logged-in Mac Terminal (keychain access), e.g.
#   open -a Terminal ~/Projects/NearbyChess/scripts/mac-side/archive.command
set -u
project_dir="$HOME/Projects/NearbyChess"
private_dir="$HOME/Private/NearbyChess"
key_dir="$HOME/Private/testflight-smoke"
mkdir -p "$private_dir" && chmod 700 "$private_dir"
result="$private_dir/archive-result.txt"
fail() { print "ARCHIVE_FAIL: $1" | tee "$result"; print "이 창은 닫아도 됩니다."; exit 1 }
print "ARCHIVE_RUNNING" > "$result"

profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
profile_path="$(find "$profile_dir" -type f -name '*.mobileprovision' -print -quit)"
[[ -n "$profile_path" ]] || fail "no provisioning profile to read the team ID from"
team_id="$(security cms -D -i "$profile_path" 2>/dev/null | plutil -extract TeamIdentifier.0 raw -o - -)"
[[ -n "$team_id" ]] || fail "team ID not found"

key_paths=("$key_dir"/AuthKey_*.p8(N))
(( ${#key_paths} == 1 )) || fail "expected exactly one API key file"
key_path="$key_paths[1]"
key_id="${${key_path:t:r}#AuthKey_}"
[[ -f "$key_dir/issuer-id.txt" ]] || fail "issuer ID file missing"
issuer_id="$(cat "$key_dir/issuer-id.txt")"

build="$(grep -E '^set\(APP_BUILD' "$project_dir/CMakeLists.txt" | grep -oE '[0-9]+')"
archive="$private_dir/NearbyChess-b$build.xcarchive"
log="$private_dir/archive-b$build.log"
rm -rf "$project_dir/build-ios" "$archive"

print "구성 중… (build $build)"
/opt/homebrew/bin/cmake -S "$project_dir" -B "$project_dir/build-ios" -G Xcode \
  -DCMAKE_OSX_SYSROOT=iphoneos -DIOS_DEVELOPMENT_TEAM="$team_id" > "$private_dir/configure.log" 2>&1 \
  || fail "configure step; see configure.log"

print "Archive 생성 중… 키체인 접근 창이 뜨면 '항상 허용'을 눌러 주세요."
xcodebuild -quiet -allowProvisioningUpdates \
  -authenticationKeyPath "$key_path" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer_id" \
  -project "$project_dir/build-ios/NearbyChess.xcodeproj" -scheme NearbyChess -configuration RelWithDebInfo \
  -destination 'generic/platform=iOS' -archivePath "$archive" archive > "$log" 2>&1 \
  || fail "archive step; see archive-b$build.log"

# CMake's build directory keeps the dSYM outside the archive; copy it in for crash symbolication.
dsym="$project_dir/build-ios/RelWithDebInfo-iphoneos/NearbyChess.app.dSYM"
[[ -d "$dsym" ]] && cp -R "$dsym" "$archive/dSYMs/"

codesign --verify --deep --strict "$archive/Products/Applications/NearbyChess.app" 2>>"$log" \
  || fail "codesign verification"
print "ARCHIVE_PASS build $build" | tee "$result"
print "이 창은 닫아도 됩니다."
