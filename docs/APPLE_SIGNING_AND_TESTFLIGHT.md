# Apple signing, IPA export, and TestFlight

VECTOR never stores certificates, provisioning profiles, Apple ID passwords, 2FA codes, or App Store Connect API keys in git. Those values belong only in GitHub Actions secrets, or in another CI secret manager.

The signed path is `.github/workflows/ios-release.yml`. It is `workflow_dispatch` only. Pull requests continue to use the unsigned `ios.yml` workflow.

## Prerequisites

- Paid Apple Developer Program membership
- App ID for `app.vector.codmcalibrator` (change the bundle identifier first if it is unavailable)
- App Store Connect app record with the same bundle identifier
- A Mac or hosted macOS runner with Xcode 27.1
- Permission to create GitHub repository secrets

## 1. Create a distribution certificate

On a Mac you control:

1. Open **Keychain Access → Certificate Assistant → Request a Certificate From a Certificate Authority**.
2. Save the CSR to disk.
3. In [Apple Developer Certificates](https://developer.apple.com/account/resources/certificates/list), create an **Apple Distribution** certificate (or **Apple Development** if you will export with `development`).
4. Download the `.cer` and install it in Keychain Access.
5. Export the certificate **and** its private key as a `.p12`. Set a strong export password.

Encode the file for GitHub, without committing it:

```sh
base64 -i Certificates.p12 | tr -d '\n' > certificate.p12.base64
```

Store the base64 text as `IOS_CERTIFICATE_P12_BASE64` and the export password as `IOS_CERTIFICATE_PASSWORD`. Delete the local base64 file afterwards.

## 2. Create a provisioning profile

1. Register the VECTOR bundle identifier if needed.
2. Create a profile that matches the export method:
   - `app-store` → App Store Connect / TestFlight profile
   - `ad-hoc` → Ad Hoc profile that includes the test iPhone UDID
   - `development` → Development profile
3. Download the `.mobileprovision`.

```sh
base64 -i VECTOR.mobileprovision | tr -d '\n' > profile.base64
```

Store that value as `IOS_PROVISIONING_PROFILE_BASE64`. Also store your 10-character Team ID as `IOS_TEAM_ID`.

Optional: `IOS_KEYCHAIN_PASSWORD`. If it is absent, the workflow generates a temporary password for the ephemeral keychain.

## 3. Create an App Store Connect API key

Needed only when `upload_to_testflight` is true.

1. App Store Connect → **Users and Access → Integrations → App Store Connect API**.
2. Generate a team key with at least the **Developer** role. Prefer the lowest role that can upload builds.
3. Copy the **Key ID** and **Issuer ID**.
4. Download the `.p8` once. Apple will not show it again.

```sh
base64 -i AuthKey_XXXXXXXXXX.p8 | tr -d '\n' > asc.p8.base64
```

GitHub secrets:

| Secret | Value |
| --- | --- |
| `ASC_API_KEY_ID` | Key ID |
| `ASC_API_ISSUER_ID` | Issuer ID |
| `ASC_API_KEY_P8_BASE64` | Base64 of the `.p8` file |

The workflow writes the key to `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` on the runner and deletes it in `if: always()`.

## 4. Configure GitHub Secrets

Repository → **Settings → Secrets and variables → Actions**:

- `IOS_CERTIFICATE_P12_BASE64`
- `IOS_CERTIFICATE_PASSWORD`
- `IOS_PROVISIONING_PROFILE_BASE64`
- `IOS_TEAM_ID`
- `IOS_KEYCHAIN_PASSWORD` (optional)
- `ASC_API_KEY_ID` (TestFlight)
- `ASC_API_ISSUER_ID` (TestFlight)
- `ASC_API_KEY_P8_BASE64` (TestFlight)

Never paste these values into issues, pull requests, or source files.

## 5. Trigger `ios-release.yml`

1. Open **Actions → iOS Release → Run workflow**.
2. Choose `export_method`: `app-store`, `development`, or `ad-hoc`.
3. Set `upload_to_testflight` to false for the first signed export.
4. Download the `VECTOR-ipa` artifact from the completed run.

The workflow:

1. Selects Xcode 27+
2. Generates `VECTOR.xcodeproj` with XcodeGen
3. Runs Simulator XCTest
4. Imports the `.p12` and `.mobileprovision` into a temporary keychain
5. Archives with `xcodebuild archive`
6. Writes `ExportOptions.plist` from `config/ExportOptions.template.plist`
7. Exports an `.ipa`
8. Uploads the `.ipa` as a workflow artifact
9. Optionally uploads to TestFlight with `xcrun altool --upload-app`
10. Deletes the temporary keychain, profiles, and API key even if a previous step failed

## 6. Local macOS export

On a Mac that already has the certificate and profile installed:

```sh
export EXPORT_METHOD=app-store
export TEAM_ID=YOURTEAMID
export PROVISIONING_PROFILE_NAME='VECTOR App Store'
export BUNDLE_ID=app.vector.codmcalibrator
scripts/export-ipa.sh
```

`scripts/export-ipa.sh` never prompts for an Apple ID password.

## After TestFlight upload

Apple processes the build before it appears in TestFlight. Watch the App Store Connect email and the TestFlight tab. Processing failure is an Apple-side or binary issue, not a GitHub artifact issue.

Internal testers can install from the TestFlight app. External testing requires Apple’s beta review.
