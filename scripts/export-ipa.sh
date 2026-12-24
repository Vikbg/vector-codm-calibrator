#!/usr/bin/env bash
set -euo pipefail

# Builds a signed VECTOR archive and exports an .ipa on macOS.
# Signing material must come from the environment or a CI secret store.
# This script never asks for an Apple ID password or a 2FA code.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

EXPORT_METHOD="${EXPORT_METHOD:-app-store}"
TEAM_ID="${TEAM_ID:-}"
BUNDLE_ID="${BUNDLE_ID:-app.vector.codmcalibrator}"
PROVISIONING_PROFILE_NAME="${PROVISIONING_PROFILE_NAME:-}"
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT/build/VECTOR.xcarchive}"
EXPORT_PATH="${EXPORT_PATH:-$ROOT/build/ipa}"
TEMPLATE="${EXPORT_OPTIONS_TEMPLATE:-$ROOT/config/ExportOptions.template.plist}"
EXPORT_OPTIONS="${EXPORT_OPTIONS_PLIST:-$ROOT/build/ExportOptions.plist}"

if ! command -v xcodebuild >/dev/null; then
  echo "xcodebuild is required. Run this script on macOS with Xcode 27 or later." >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null; then
  echo "XcodeGen is required: brew install xcodegen" >&2
  exit 1
fi

case "$EXPORT_METHOD" in
  app-store|development|ad-hoc) ;;
  *)
    echo "EXPORT_METHOD must be app-store, development, or ad-hoc (got '$EXPORT_METHOD')." >&2
    exit 1
    ;;
esac

if [[ -z "$TEAM_ID" || -z "$PROVISIONING_PROFILE_NAME" ]]; then
  echo "TEAM_ID and PROVISIONING_PROFILE_NAME are required and must come from the environment." >&2
  exit 1
fi

if [[ -z "$CODE_SIGN_IDENTITY" ]]; then
  if [[ "$EXPORT_METHOD" == "development" ]]; then
    CODE_SIGN_IDENTITY="Apple Development"
  else
    CODE_SIGN_IDENTITY="Apple Distribution"
  fi
fi

if [[ ! -f "$TEMPLATE" ]]; then
  echo "Missing ExportOptions template at $TEMPLATE" >&2
  exit 1
fi

mkdir -p "$ROOT/build" "$EXPORT_PATH"

export EXPORT_METHOD TEAM_ID BUNDLE_ID PROVISIONING_PROFILE_NAME CODE_SIGN_IDENTITY

python3 - "$TEMPLATE" "$EXPORT_OPTIONS" <<'PY'
import os, sys
src, dst = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8").read()
replacements = {
    "__EXPORT_METHOD__": os.environ["EXPORT_METHOD"],
    "__TEAM_ID__": os.environ["TEAM_ID"],
    "__BUNDLE_ID__": os.environ.get("BUNDLE_ID", "app.vector.codmcalibrator"),
    "__PROVISIONING_PROFILE_NAME__": os.environ["PROVISIONING_PROFILE_NAME"],
    "__CODE_SIGN_IDENTITY__": os.environ["CODE_SIGN_IDENTITY"],
}
for key, value in replacements.items():
    if not value:
        raise SystemExit(f"Missing value for {key}")
    if any(ch in value for ch in "<>&"):
        raise SystemExit(f"Refusing unsafe character in {key}")
    text = text.replace(key, value)
if "__" in text:
    raise SystemExit("ExportOptions still contains unsubstituted placeholders")
open(dst, "w", encoding="utf-8").write(text)
PY

xcodegen generate

xcodebuild archive \
  -project VECTOR.xcodeproj \
  -scheme VECTOR \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  PROVISIONING_PROFILE_SPECIFIER="$PROVISIONING_PROFILE_NAME"

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS"

IPA="$(find "$EXPORT_PATH" -name '*.ipa' | head -n 1)"
if [[ -z "$IPA" ]]; then
  echo "Export finished but no .ipa was produced in $EXPORT_PATH" >&2
  exit 1
fi

echo "Exported $IPA"
