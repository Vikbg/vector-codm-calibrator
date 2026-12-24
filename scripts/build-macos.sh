#!/usr/bin/env bash
set -euo pipefail

# Remote macOS helper. This script never asks for an Apple ID password or 2FA code.
# Signing material must come from the CI secret store, not from this repository.

if ! command -v xcodebuild >/dev/null; then
  echo "xcodebuild is required. Run this script on macOS with Xcode 27 or later." >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null; then
  echo "XcodeGen is required: brew install xcodegen" >&2
  exit 1
fi

xcodebuild -version
xcodegen generate

xcodebuild test \
  -project VECTOR.xcodeproj \
  -scheme VECTOR \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild build \
  -project VECTOR.xcodeproj \
  -scheme VECTOR \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO
