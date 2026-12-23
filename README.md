# VECTOR

Repository: `vector-codm-calibrator`.

VECTOR is a native iOS research prototype for measuring a player's CODM training performance and testing sensitivity changes experimentally. It is an independent project and is not affiliated with or endorsed by Activision or Tencent.

## Current milestone

This repository intentionally implements a Phase 1 prototype: a SwiftUI shell that requests full-display capture through Apple's ScreenCaptureKit picker, checks for an image buffer and a new-frame status, and reports received-frame count and recent sample rate without saving image data. Screen capture requires an iPhone running iOS 27 or later. The iOS Simulator does not provide a meaningful CODM capture test.

The capture path is passive. It does not read CODM files or memory, inject code, simulate touch, draw an overlay, or change game settings. Sensitivity edits remain manual. Pause/resume, persistent session reports, target detection, and aim metrics are not implemented. No game-specific target detector or accuracy metric is claimed in this milestone.

## Requirements and project generation

- macOS with Xcode 27 or later and the iOS 27 SDK
- XcodeGen (`brew install xcodegen`)
- An iPhone running iOS 27 or later for the real full-screen capture acceptance test

The GitHub Actions workflow rejects Xcode versions older than 27 before building.

From the repository root on macOS:

```sh
xcodegen generate
xcodebuild -project VECTOR.xcodeproj -scheme VECTOR \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO test
```

Open `VECTOR.xcodeproj` in Xcode to configure a development team and install on a device. The bundle identifier defaults to `app.vector.codmcalibrator`; change it before distribution if it is unavailable. No Apple ID password, 2FA code, signing certificate, or provisioning profile belongs in this repository.

## Capture and privacy

The user explicitly starts capture and chooses content in the system-provided picker. The target includes the `screen-capture` background mode and a screen-capture purpose string. Microphone and camera controls are disabled. The sample output checks validity, image-buffer presence, frame status, and presentation timestamps; it does not retain pixel buffers or create video files. The stream queue is limited to three frames, and the FPS estimator retains at most 120 timestamps. Full-display capture can include any visible personal information; iOS displays its own capture indicator and can interrupt a stream at any time.

The app must be tested on a physical iPhone before claiming reliable background capture with CODM. The acceptance check is to start a session, choose full display, switch to CODM, verify the sample count increases, return to VECTOR, and stop capture. This Linux workspace has no Xcode, Apple SDK, iOS Simulator, or device, so that hardware acceptance test has not been performed here.

## Linux development and remote builds

Swift sources and project configuration can be edited on Linux. Xcode generation, compilation, simulator tests, device installation, and signing require macOS. The included GitHub Actions workflow uses a hosted macOS runner and never expects signing secrets for unsigned simulator tests. Configure a remote macOS build service or self-hosted runner for device archives and TestFlight distribution. Store any signing assets and App Store Connect API credentials only in the provider's secret manager; distribution may incur service and Apple Developer Program costs.

## Roadmap and unimplemented work

The project deliberately does not advance past the capture prototype until real-device capture has been validated. Remaining work includes capture interruption/recovery tests, adaptive resolution, pixel analysis, manual crosshair and target selection, Vision tracking, optical flow, gyroscope measurements, local profiles and session history, uncertainty-aware metrics, and experimental sensitivity optimization. No trained CODM detection model is bundled. Do not interpret the displayed capture rate as an analysis rate or a gameplay performance metric.
