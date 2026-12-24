# VECTOR

Repository: `vector-codm-calibrator`.

VECTOR is a native iOS laboratory for measuring a player's Call of Duty: Mobile training performance and testing sensitivity changes experimentally. It is an independent project and is not affiliated with or endorsed by Activision or Tencent.

The product goal is scientific measurement, not a claim that one sensitivity is perfect. VECTOR never reads CODM files or memory, never injects code, never simulates touch, and never draws an in-game overlay. Sensitivity edits stay manual.

## What this branch implements

This branch steps the Phase 1 capture prototype up into a modular on-device lab:

- Hardened capture session states: start, pause, resume, stop, interruption, and explicit simulator unavailability
- Adaptive analysis sampling at 15 FPS (economy) or 30 FPS (high precision), with original timestamps preserved
- System telemetry: thermal state, memory footprint, captured FPS versus analyzed FPS
- Video-import fallback through AVFoundation, feeding the same frame pipeline as live capture
- Computer-vision modules: crosshair localization with manual offset, pluggable target detection, Vision object tracking, optical flow, camera-motion estimation, and CoreMotion gyroscope access
- CODM profiles, local persistence, profile comparison, OCR parsing of settings screenshots, mathematical aim metrics, exercise analyzers, Gaussian-process / Bayesian optimization, A/B/A trial tracking, and JSON/CSV reports
- SwiftUI sections: Dashboard, Live Session, Calibration, Optimizer, Player Profile

No trained CODM Core ML detector is bundled. `UnavailableCoreMLDetector` returns no targets. Synthetic tests use a color-blob detector. Real CODM footage still needs manual target selection plus Vision tracking until a documented dataset and model exist.

## What CI verifies

GitHub Actions on Xcode 27.1:

- Generates the Xcode project with XcodeGen
- Builds and runs XCTest on the iPhone 18 Pro simulator
- Builds the device slice with `generic/platform=iOS` and `CODE_SIGNING_ALLOWED=NO`, so the ScreenCaptureKit device branch is compile-checked without signing credentials

Simulator tests cover mathematical metrics, Gaussian-process acquisition, cost functions, profile persistence, JSON/CSV export, adaptive sampling, synthetic pixel-buffer trajectories, tracking loss, direction changes, irregular timestamps, and generated-video import.

## What still requires a real iPhone and real CODM footage

The following are implemented in source but **not** validated on hardware in this repository:

- Full-display ScreenCaptureKit capture of CODM, including background `screen-capture` continuation
- Pause/resume/interruption behavior of a live system stream
- Crosshair and target tracking on real game frames
- Optical-flow camera rotation on a real firing range
- Gyroscope correlation with visible camera motion
- OCR of real CODM settings screenshots
- Any accuracy, latency, battery, or thermal figure

Do not treat simulator XCTest success as proof of real-device capture or gameplay measurement. No accuracy percentage is published because none has been measured on CODM footage.

Pixels are never presented as degrees unless a FOV calibration is present. VECTOR cannot observe finger travel: ScreenCaptureKit does not provide CODM touch events.

## Requirements

- macOS with Xcode 27 or later and the iOS 27 SDK
- XcodeGen (`brew install xcodegen`)
- An iPhone running iOS 27 or later for the real capture acceptance test

This Linux workspace has no Xcode, Apple SDK, iOS Simulator, or device. Compilation and XCTest run on the remote macOS GitHub Actions runner.

From the repository root on macOS:

```sh
xcodegen generate
xcodebuild -project VECTOR.xcodeproj -scheme VECTOR \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO test

xcodebuild build -project VECTOR.xcodeproj -scheme VECTOR \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO
```

`scripts/build-macos.sh` runs the same unsigned simulator and device checks.

## Linux development and remote macOS builds

Swift sources and project configuration can be edited on Linux. Xcode generation, compilation, simulator tests, device installation, and signing require macOS.

Typical remote workflow:

1. Push the branch.
2. Let GitHub Actions, Codemagic, or another macOS runner generate the project and compile.
3. For a device install, open `VECTOR.xcodeproj` on a Mac, select a development team, and run on an iPhone.
4. For TestFlight, archive on macOS with a distribution certificate and provisioning profile stored only in the CI secret manager, then upload with App Store Connect API keys.

The bundle identifier defaults to `app.vector.codmcalibrator`. Change it before distribution if it is unavailable. No Apple ID password, 2FA code, signing certificate, or provisioning profile belongs in this repository. Hosted macOS minutes and an Apple Developer Program membership may incur cost; free tiers are limited and are not sufficient for routine TestFlight distribution.

## Capture, import, and privacy

The user starts capture and chooses content in the system picker. The target includes the `screen-capture` background mode, a screen-capture purpose string, a motion purpose string, and a photo-library purpose string for optional video import. Microphone capture stays off. Live frames are copied, analyzed, and released. Videos are not retained by default. There is no analytics SDK.

If live capture is unavailable, import a recorded training clip. The importer decodes frames with AVFoundation and sends them through the same analysis pipeline.

## Architecture

- `Core/Capture` — ScreenCaptureKit engine, sampling, telemetry
- `Core/VideoProcessing` — pixel frames, HUD mask, import, analysis pipeline
- `Core/Vision` — crosshair, enemy tracking, optical flow, camera motion
- `Core/Motion` — gyroscope
- `Core/Metrics` — `e(t)`, `e'(t)`, RMSE, lag, settling, reliability
- `Core/Calibration` — profiles, OCR, angular conversion
- `Core/Exercises` — tracking, flick, micro-adjustments, rotations, recoil, ADS, gyroscope
- `Core/Optimizer` — Gaussian process, Expected Improvement, multi-objective `J(S)`, A/B/A
- `Core/Storage` and `Core/Reporting` — local JSON state, session reports
- `Features/` — SwiftUI interface

## Scientific limits

- Automatic enemy detection for CODM is not claimed.
- A recommendation is withheld until repeated trials and an A/B/A comparison beat observed noise.
- Human performance is treated as noisy. VECTOR does not apply a single proportional correction and stop.
- The app cannot change CODM settings. It can only propose a value to copy.

## Device acceptance still pending

Start a session on an iPhone, choose full display, switch to CODM training, confirm captured and analyzed FPS move independently, pause and resume, stop, then repeat with an imported clip. Until that run exists, live capture remains device-pending.
