# Install VECTOR on iPhone 18 Pro and run hardware acceptance

Simulator XCTest success is not a hardware result. Full-display ScreenCaptureKit capture, Vision tracking on real CODM footage, gyroscope correlation, and any latency or thermal figure must be checked on a physical iPhone running iOS 27 or later. The CI destination name is **iPhone 18 Pro**.

VECTOR is an independent laboratory. It is not affiliated with or endorsed by Activision or Tencent. Analysis is passive: no memory reads, no injection, no touch simulation, and no in-game overlay. Sensitivity edits stay manual.

## Install with Xcode (direct run)

1. On a Mac with Xcode 27.1, run `xcodegen generate`.
2. Open `VECTOR.xcodeproj`.
3. Select the VECTOR target, set your development team, and keep the bundle identifier unique to your team if needed.
4. Connect the iPhone 18 Pro, trust the computer, and enable Developer Mode if iOS asks.
5. Choose the physical device as the run destination and press Run.
6. On first launch, allow Screen Capture, Motion, and Photos only when you start the corresponding action.

This path uses automatic development signing. It does not require the GitHub release secrets.

## Install with TestFlight

1. Complete [APPLE_SIGNING_AND_TESTFLIGHT.md](APPLE_SIGNING_AND_TESTFLIGHT.md).
2. Trigger `ios-release.yml` with `export_method=app-store` and `upload_to_testflight=true`.
3. Wait for Apple to finish processing.
4. Add the Apple ID as an internal tester, install TestFlight on the iPhone 18 Pro, and install VECTOR.

Ad Hoc installs use `export_method=ad-hoc` and a profile that contains the device UDID. Development installs use `export_method=development`.

## Install the unsigned IPA for free (SideStore / AltStore / Sideloadly)

GitHub Actions can build `VECTOR-unsigned.ipa` without an Apple Developer Program membership. The IPA is unsigned, so the iPhone cannot install it by opening the file directly. SideStore, AltStore, and Sideloadly re-sign it with a free Apple ID, then install it on the device.

1. Open this repository on GitHub and go to **Actions**.
2. Open a successful **iOS Unsigned IPA (Sideload)** run from `main`, a pull request, or a manual **Run workflow**.
3. Under **Artifacts**, download **VECTOR-unsigned-ipa**. If GitHub wraps the download in another zip, extract it and keep `VECTOR-unsigned.ipa`.
4. Artifacts expire after 30 days. Re-run the workflow if the download is gone.
5. Install with one of these free tools:
   - **SideStore**: open SideStore on the iPhone, tap **+**, and choose `VECTOR-unsigned.ipa`.
   - **AltStore**: connect the iPhone, open AltStore on the computer, and install `VECTOR-unsigned.ipa` with your Apple ID.
   - **Sideloadly**: connect the iPhone, drag `VECTOR-unsigned.ipa` into Sideloadly, sign in with a free Apple ID, and start.
6. On the iPhone, trust the developer profile if iOS asks (**Settings → General → VPN & Device Management**).
7. Free Apple ID installs expire after 7 days. Refresh or reinstall before they expire.

This path does not use TestFlight and does not need the signing secrets from `ios-release.yml`. A free Apple ID still has Apple's sideload limits, typically three apps and a 7-day lifetime. Installing the IPA does not replace the hardware checklist below: full-display capture still needs a physical iPhone on iOS 27 or later.

## Hardware acceptance checklist

Record the date, iOS version, CODM version, FOV, and whether each step passed. Do not publish an accuracy percentage from this checklist.

### Phase 1 — live ScreenCaptureKit capture

1. Open VECTOR → **Session**.
2. Tap **Démarrer une session** and choose **full display** in the system picker.
3. Confirm the system capture indicator is visible. VECTOR must not hide it.
4. Switch to CODM training. Return to VECTOR and confirm **Images reçues** and captured FPS increase.
5. Confirm analyzed FPS can differ from captured FPS.
6. Pause, confirm the sample count stops growing, resume, then stop.
7. Confirm microphone capture stayed off and no video file was kept by default.
8. Optional: start capture, leave VECTOR in the background, and confirm samples continue or that interruption is reported honestly.

Pass only if a physical device produced a growing sample count from a user-started full-display stream.

### Phase 2 — Vision tracking on a real CODM firing range

1. Import a recorded firing-range clip, or use a live session after Phase 1 works.
2. On the clip preview, drag a box around one visible target. This seeds the existing pipeline.
3. Optionally switch to **Réticule** and tap the visible crosshair to set the manual offset.
4. Run analysis. Confirm tracking loss is reported when the target leaves the frame instead of inventing a box.
5. If you imported a personal `.mlpackage` or `.mlmodelc`, run the local benchmark. Treat latency, memory, and thermal readings as device measurements. Do not treat them as CODM accuracy.
6. If no user model is installed, confirm the UI still says that automatic CODM detection is unavailable.

### Phase 3 — FOV / angle calibration

1. Open **Calibration** and enter the horizontal FOV actually used in CODM.
2. Enter the device screen width and height in the active profile if they are still zero. Until FOV **and** resolution are present, VECTOR must keep showing pixels.
3. Repeat a short tracking clip. Confirm charts and RMSE stay in pixels without calibration, and switch to degrees only after a valid FOV calibration.
4. Confirm rotation exercises refuse to present degrees when calibration is missing.

### Phase 4 — exercises

Run each exercise once on the firing range or an equivalent training course, with the same profile:

- Tracking horizontal
- Tracking vertical
- Flick
- Micro-ajustements
- Rotation 180° / 360° / 720°
- Contrôle du recul
- ADS / Quickscope
- Gyroscope (physical device required)

For each run, confirm a local session is stored, the reliability badge is shown, and notes still say that VECTOR cannot observe CODM touch events.

### Phase 5 — A/B/A optimizer trials

1. Record at least two baseline **A** sessions at the current camera sensitivity.
2. Copy the proposed value only after VECTOR actually emits a recommendation. If it withholds one, that is a valid outcome.
3. Change the sensitivity **manually** in CODM. VECTOR cannot apply it.
4. Record a candidate **B** session.
5. Restore the original sensitivity manually and record the confirmation **A**.
6. Open **Optimizer**. Confirm the Gaussian-process `J(S)` curve, uncertainty band, observed trial points, and A/B/A bars use only recorded trials.
7. Confirm the recommendation, if any, still says the edit is manual.

## After the run

- Export JSON/CSV from **Profil** if you want a local copy.
- Use **Effacer toutes les données locales** if the device is shared.
- File failures with the exact step number. Do not convert a failed capture into a claimed metric.
