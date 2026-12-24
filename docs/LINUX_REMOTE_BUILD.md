# Linux development and remote macOS builds

VECTOR is a native iOS 27 / Swift 6 application. Swift sources, tests, docs, and GitHub Actions YAML can be edited on Linux. Xcode project generation, compilation, Simulator XCTest, device archives, signing, and TestFlight upload require macOS with Xcode 27 or later.

This repository’s CI already uses a hosted macOS runner labeled `xcode-27`. The unsigned workflow `.github/workflows/ios.yml` never needs Apple certificates.

## What you can do on Linux

- Edit `App/`, `Core/`, `Features/`, `Tests/`, `project.yml`, scripts, and docs
- Review pull requests and GitHub Actions logs
- Trigger `ios.yml` or `ios-release.yml`

## What still requires macOS

- `xcodegen generate`
- `xcodebuild test` on the iPhone 18 Pro Simulator
- Unsigned `generic/platform=iOS` device compile
- Signed archive, `.ipa` export, and TestFlight upload

Typical loop:

1. Edit on Linux and push the branch.
2. Let GitHub Actions run `ios.yml` (Simulator tests + unsigned device build).
3. For a signed install or TestFlight build, trigger `ios-release.yml` after the secrets in [APPLE_SIGNING_AND_TESTFLIGHT.md](APPLE_SIGNING_AND_TESTFLIGHT.md) are configured.
4. Install on a physical iPhone using [IPHONE_INSTALLATION_AND_ACCEPTANCE.md](IPHONE_INSTALLATION_AND_ACCEPTANCE.md).

## GitHub Actions hosted macOS runners

This project currently targets the same runner family as `ios.yml`: a hosted image that provides Xcode 27.1 (`runs-on: xcode-27`).

As of December 2026, GitHub documents standard macOS runner usage at **$0.062 per minute** for private repositories. Included compute is a monthly dollar allowance, not a fixed minute bucket:

| Plan | Included compute / month | Approximate standard macOS minutes |
| --- | --- | --- |
| GitHub Free | $12 | about 193 |
| GitHub Pro / Team | $18 | about 290 |
| GitHub Enterprise Cloud | $300 | about 4,838 |

Public repositories still run standard hosted runners at no charge. Larger macOS runners cost more and are not free on public repositories. Jobs are rounded up to a whole minute. Free and Team plans allow a limited number of concurrent macOS jobs.

A Simulator test job plus an unsigned device build often consumes several macOS minutes. A signed archive plus TestFlight upload consumes more. Treat the free allowance as enough for occasional CI, not for repeated signed archives.

Always confirm current rates on [GitHub Actions runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing) before budgeting.

## Codemagic

Codemagic is a practical alternative when you want a dedicated macOS M2/M4 queue.

As of December 2026:

- Personal free plan: **250 macOS M2 minutes per month**, refilled on the 1st, one parallel build, 120-minute build limit
- Pay as you go after the free allowance: **$0.095 / minute** on Mac mini M2, **$0.114 / minute** on Mac mini M4
- Team accounts do not receive the personal free minutes

A full VECTOR Simulator test run can consume a large fraction of the 250 free minutes. Use Codemagic for signed archives if GitHub’s included compute is exhausted, and keep unsigned CI on GitHub when possible.

Confirm current numbers on [Codemagic pricing](https://docs.codemagic.io/billing/pricing/).

## Self-hosted Mac

A Mac mini on your network avoids hosted-minute limits. Register it as a GitHub self-hosted runner or a Codemagic machine, install Xcode 27.1 and XcodeGen, and keep signing assets in the runner’s secret store. Do not copy `.p12`, `.mobileprovision`, `.p8`, Apple ID passwords, or 2FA codes into this repository.

## Cost control

- Keep `ios.yml` unsigned. It is the pull-request gate.
- Trigger `ios-release.yml` only when you actually need an `.ipa`.
- Leave `upload_to_testflight` false until the exported artifact looks correct.
- Cache is unnecessary for this small project; do not add signing files to caches.
