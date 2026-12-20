#!/usr/bin/env bash
set -euo pipefail

missing=()
for name in APPLE_BUNDLE_ID APPLE_TEAM_ID APPLE_API_KEY_ID APPLE_API_ISSUER_ID APPLE_API_KEY_P8; do
  if [[ -z ${!name:-} ]]; then
    missing+=("$name")
  fi
done
if (( ${#missing[@]} )); then
  printf 'Missing from the app-store GitHub environment: %s\n' "${missing[*]}" >&2
  exit 1
fi

if [[ ! "$APPLE_API_KEY_P8" == *"BEGIN PRIVATE KEY"* ]]; then
  printf 'APPLE_API_KEY_P8 must contain the downloaded App Store Connect .p8 file.\n' >&2
  exit 1
fi

umask 077
build_directory="$(mktemp -d "${RUNNER_TEMP:?}/vizio-remote.XXXXXX")"
trap 'rm -rf -- "$build_directory"' EXIT
key_path="$build_directory/AuthKey.p8"
printf '%s\n' "$APPLE_API_KEY_P8" > "$key_path"
unset APPLE_API_KEY_P8

signing_options=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$key_path"
  -authenticationKeyID "$APPLE_API_KEY_ID"
  -authenticationKeyIssuerID "$APPLE_API_ISSUER_ID"
)

archive="$build_directory/VizioRemote.xcarchive"
xcodebuild archive \
  -project VizioRemote.xcodeproj -scheme VizioRemote \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  "${signing_options[@]}" \
  CODE_SIGN_STYLE=Automatic \
  "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" \
  "PRODUCT_BUNDLE_IDENTIFIER=$APPLE_BUNDLE_ID" \
  "CURRENT_PROJECT_VERSION=${GITHUB_RUN_NUMBER:?}.${GITHUB_RUN_ATTEMPT:?}"

export_options="$build_directory/ExportOptions.plist"
plutil -create xml1 "$export_options"
plutil -insert method -string app-store-connect "$export_options"
plutil -insert destination -string upload "$export_options"
plutil -insert signingStyle -string automatic "$export_options"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$export_options"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$export_options"

xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist "$export_options" \
  -exportPath "$build_directory/export" \
  "${signing_options[@]}"
