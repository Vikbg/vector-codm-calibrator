# VECTOR

Repository: `vector-codm-calibrator`.

VECTOR is a native iOS laboratory for measuring a player's Call of Duty: Mobile training performance and testing sensitivity changes experimentally. It is an independent project and is not affiliated with or endorsed by Activision or Tencent.

The product goal is scientific measurement, not a claim that one sensitivity is perfect. VECTOR never reads CODM files or memory, never injects code, never simulates touch, and never draws an in-game overlay. Sensitivity edits stay manual.

## What this branch implements

This branch keeps the Phase 1–5 modular lab and adds Phases 6–8:

- Hardened capture session states, adaptive 15/30 FPS analysis sampling, thermal/memory telemetry, and AVFoundation video import
- Crosshair localization, pluggable detection, Vision tracking, optical flow, camera-motion estimation, and gyroscope access
- CODM profiles, aim metrics, exercises, Gaussian-process optimization, A/B/A trials, and JSON/CSV reports
- **Phase 6:** user-imported Core ML loader (`MLModelConfiguration.computeUnits = .all`) with `UnavailableCoreMLDetector` as the honest fallback, plus an on-device detector benchmark for latency, memory, and thermal state
- **Phase 7:** Swift Charts for `e(t)` / `e'(t)`, Gaussian-process `J(S)` with uncertainty, A/B/A comparison, and session progression; interactive clip-frame calibration; copyable sensitivity checklist; local export and wipe
- **Phase 8:** remote macOS signing workflow, `.ipa` export scripts, and TestFlight upload from Linux-triggered CI

No trained CODM Core ML detector is bundled. A user may import a personal `.mlpackage` or `.mlmodelc`; VECTOR does not claim that model's accuracy. When no model is loaded, VECTOR runs a deterministic on-device Vision CV pipeline (`Vision CV (Cibles & LEDs)`) that looks for training-range bullseyes and CODM red shoulder LEDs, classifies Hipfire / ADS / Lunette, and tracks the screen-center reticle. That CV path is not a neural network. If a Core ML model is loaded, detections are fused and labeled `Core ML + Vision CV (Cibles & LEDs)`. Manual review remains optional. Synthetic tests still use a color-blob detector.

Core ML dispatch is automatic across CPU, GPU, and Neural Engine. VECTOR never claims manual pinning of a Neural Engine core.

## What CI verifies

GitHub Actions on Xcode 27.1:

- Generates the Xcode project with XcodeGen
- Builds and runs XCTest on the iPhone 18 Pro simulator
- Builds the device slice with `generic/platform=iOS` and `CODE_SIGNING_ALLOWED=NO`, so the ScreenCaptureKit device branch is compile-checked without signing credentials

Simulator tests cover mathematical metrics, Gaussian-process acquisition, cost functions, profile persistence, JSON/CSV export, adaptive sampling, synthetic pixel-buffer trajectories, tracking loss, direction changes, irregular timestamps, generated-video import, chart unit gating, Core ML fallback, detector benchmark reporting, clip-coordinate normalization, synthetic bullseye and red-LED detection, sniper-scope classification, automatic frame-sequence analysis, and French CODM sensitivity mapping.

Signed archives are **not** part of pull-request CI. Use `.github/workflows/ios-release.yml` after configuring secrets. Pull requests and `main` also run `.github/workflows/ios-unsigned-ipa.yml`, which uploads `VECTOR-unsigned.ipa` for free sideloading with SideStore, AltStore, or Sideloadly.

## What still requires a real iPhone and real CODM footage

The following are implemented in source but **not** validated on hardware in this repository:

- Full-display ScreenCaptureKit capture of CODM, including background `screen-capture` continuation
- Pause/resume/interruption behavior of a live system stream
- Crosshair and target tracking on real game frames
- Optical-flow camera rotation on a real firing range
- Gyroscope correlation with visible camera motion
- OCR of real CODM settings screenshots
- Any accuracy, latency, battery, or thermal figure from a physical device
- Loading and benchmarking a real user-supplied Core ML model on device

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

- [docs/LINUX_REMOTE_BUILD.md](docs/LINUX_REMOTE_BUILD.md) — Linux edit loop, GitHub Actions / Codemagic runners, pricing and free-tier limits
- [docs/APPLE_SIGNING_AND_TESTFLIGHT.md](docs/APPLE_SIGNING_AND_TESTFLIGHT.md) — distribution certificate, profile, App Store Connect API key, GitHub Secrets, `ios-release.yml`
- [docs/IPHONE_INSTALLATION_AND_ACCEPTANCE.md](docs/IPHONE_INSTALLATION_AND_ACCEPTANCE.md) — iPhone 18 Pro install, free unsigned IPA sideload, and Phase 1–5 hardware checklist

The bundle identifier defaults to `app.vector.codmcalibrator`. Change it before distribution if it is unavailable. No Apple ID password, 2FA code, signing certificate, provisioning profile, or API key belongs in this repository. Hosted macOS minutes and an Apple Developer Program membership may incur cost; free tiers are limited and are not sufficient for routine TestFlight distribution.

## Capture, import, and privacy

The user starts capture and chooses content in the system picker. The target includes the `screen-capture` background mode, a screen-capture purpose string, a motion purpose string, and a photo-library purpose string for optional video import. Microphone capture stays off. Live frames are copied, analyzed, and released. Videos are not retained by default. There is no analytics SDK and no network upload.

If live capture is unavailable, import a recorded training clip. VECTOR offers a 1-tap **Analyser automatiquement** workflow with live progress (frames, targets, aim-state breakdown, detector badge). The interactive frame picker remains an optional manual review tool. Frames are decoded with AVFoundation and sent through the same analysis pipeline.

Player Profile can copy a CODM sensitivity checklist, export local JSON/CSV, and wipe local history, models, and state. Checklist values must still be entered manually in CODM.

## Architecture

- `Core/Capture` — ScreenCaptureKit engine, sampling, telemetry
- `Core/VideoProcessing` — pixel frames, HUD mask, import, preview extraction, analysis pipeline
- `Core/Vision` — crosshair, bullseye and red-LED CV detectors, aim-state classifier, hybrid Core ML fusion, optical flow, camera motion, Core ML loader, detector benchmark
- `Core/Motion` — gyroscope
- `Core/Metrics` — `e(t)`, `e'(t)`, RMSE, lag, settling, reliability
- `Core/Calibration` — profiles, OCR, angular conversion
- `Core/Exercises` — tracking, flick, micro-adjustments, rotations, recoil, ADS, gyroscope
- `Core/Optimizer` — Gaussian process, Expected Improvement, multi-objective `J(S)`, A/B/A
- `Core/Charts` — unit-gated chart series builders
- `Core/Storage` and `Core/Reporting` — local JSON state, session reports
- `Features/` — SwiftUI interface, including Charts and clip calibration
- `scripts/` and `.github/workflows/` — unsigned CI and optional signed export

## Scientific limits

- Automatic CODM detection is classical computer vision plus an optional user-imported Core ML model. VECTOR never claims a Core ML network ran when only Vision CV ran.
- An imported Core ML model is user-supplied. VECTOR does not publish a fabricated accuracy figure for it or for the CV detector.
- Clip advice is an observation from the imported footage. A validated sensitivity change still requires repeated trials and A/B/A.
- A recommendation is withheld until repeated trials and an A/B/A comparison beat observed noise.
- Human performance is treated as noisy. VECTOR does not apply a single proportional correction and stop.
- The app cannot change CODM settings. It can only propose a value to copy.

## Device acceptance still pending

Start a session on an iPhone, choose full display, switch to CODM training, confirm captured and analyzed FPS move independently, pause and resume, stop, then repeat with an imported clip. Follow [docs/IPHONE_INSTALLATION_AND_ACCEPTANCE.md](docs/IPHONE_INSTALLATION_AND_ACCEPTANCE.md). Until that run exists, live capture remains device-pending.
