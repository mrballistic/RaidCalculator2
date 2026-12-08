#!/usr/bin/env bash
# Archive the app with Xcode (automatic signing) and, only with --upload, send
# the archive to App Store Connect / TestFlight. The same pattern as
# the-dungeon-hates-you's scripts/ios-testflight.sh.
#   scripts/ios-testflight.sh            archive, print the archive path
#   scripts/ios-testflight.sh --upload   the same, then upload
#
# The build number is the commit count (git rev-list --count HEAD), as in
# deploy.yml, so a build from here and one from CI never collide and the
# number in the app's About section names a commit.
set -euo pipefail

upload=0
for arg in "$@"; do
  case "$arg" in
    --upload) upload=1 ;;
    *) echo "usage: $0 [--upload]" >&2; exit 2 ;;
  esac
done

repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"

# App Store Connect API key (team-wide), so uploads don't depend on Xcode's
# sign-in. Settings live outside the repo; the .p8 never enters it:
#   ~/.appstoreconnect/raid-calculator.env, or the-dungeon-hates-you's (the
#   key is the team's, not one app's), with
#     ASC_KEY_ID=...  ASC_ISSUER_ID=...  [ASC_KEY_PATH=... (default: the usual AuthKey_<id>.p8)]
asc_env="${ASC_ENV:-$HOME/.appstoreconnect/raid-calculator.env}"
[ -f "$asc_env" ] || asc_env="$HOME/.appstoreconnect/the-dungeon-hates-you.env"
asc_auth=()
if [ -f "$asc_env" ]; then
  # shellcheck disable=SC1090
  . "$asc_env"
  ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID:-}.p8}"
  if [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] && [ -f "$ASC_KEY_PATH" ]; then
    asc_auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
    echo "==> Using an App Store Connect API key from $(basename "$asc_env")"
  else
    echo "note: $asc_env is incomplete (needs ASC_KEY_ID, ASC_ISSUER_ID and the .p8); using Xcode's sign-in"
  fi
fi

team=89YJQ4UB7V
build_number="$(git rev-list --count HEAD)"
version="$(sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' "RAID Calculator.xcodeproj/project.pbxproj" | head -1)"
stamp="$(date +%Y%m%d-%H%M%S)"
out="build/ios/$stamp-b$build_number"
archive="$out/RAIDCalculator.xcarchive"
mkdir -p "$out"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "warning: uncommitted changes; build $build_number won't match its commit exactly" >&2
fi

echo "==> Archiving $version ($build_number)"
xcodebuild archive \
  -project "RAID Calculator.xcodeproj" \
  -scheme "RAID Calc" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$archive" \
  -allowProvisioningUpdates \
  ${asc_auth[@]+"${asc_auth[@]}"} \
  DEVELOPMENT_TEAM="$team" \
  CURRENT_PROJECT_VERSION="$build_number" > "$out/archive.log" 2>&1 \
  || { tail -40 "$out/archive.log" >&2; echo "error: archive failed (full log: $out/archive.log)" >&2; exit 1; }
[ -d "$archive" ] || { echo "error: no archive produced" >&2; exit 1; }

plist="$archive/Info.plist"
echo "    bundle  $(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleIdentifier' "$plist")"
echo "    version $(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$plist") ($(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$plist"))"

if [ "$upload" -eq 0 ]; then
  echo "Archive succeeded: $repo/$archive"
  echo "Run again with --upload to send it to TestFlight."
  exit 0
fi

echo "==> Uploading to App Store Connect"
# The committed ExportOptions.plist carries a placeholder team ID.
cp ExportOptions.plist "$out/ExportOptions.plist"
plutil -replace teamID -string "$team" "$out/ExportOptions.plist"
# Xcode's IPA packaging calls rsync and expects Apple's (openrsync); Homebrew's
# rsync earlier on PATH makes it fail with "Copy failed". Use system tools only.
PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist "$out/ExportOptions.plist" \
  -exportPath "$out/upload" \
  -allowProvisioningUpdates \
  ${asc_auth[@]+"${asc_auth[@]}"} > "$out/upload.log" 2>&1 \
  || { tail -40 "$out/upload.log" >&2; echo "error: upload failed (full log: $out/upload.log)" >&2; exit 1; }
echo "Upload succeeded: $version ($build_number)"
