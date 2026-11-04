# VNPT Portrait Android SDK integration

Updated 2026-11-04. This work only changes Flutter trial. No provider request,
APK packaging, phone install/run, backend, Docker, SQL or VNPay change was made.

## Supplied artifacts (read only)

- `D:/KhoaLuan/schema30-trial/vnpt-android-sdk/eKYC_SDK_AND_v3.7.4/ekyc_sdk-release-v3.7.4.aar`
- Same directory: `scanqr_ic_sdk-release-v1.0.6.aar`.
- `D:/KhoaLuan/schema30-trial/vnpt-android-sdk/[VNPT][Android] Hướng dẫn tích hợp SDK eKYC v3.7.4.pdf`.

The PDF filename says 3.7.4, but its cover/header says 3.7.3 and page 8 still names
3.7.2. Bridge classes, constants and enum getters were checked against the supplied
3.7.4 AAR with javap; no SDK file was renamed, moved or edited. Native libraries
include arm64-v8a, armeabi-v7a, x86 and x86_64; the `.bic` models are embedded.

## Implemented

`VnptPortraitChannel.kt` registers `vn.rentcam.rentcam/vnpt_portrait` alongside the
existing crypto channel. It uses the official `VnptPortraitActivity`, ADVANCED,
FACE_FULL (far/near), front camera, Vietnamese and SnapLease primary colors.
MainActivity delegates only the bridge's own activity/permission request codes.

`capturePortrait` runs the real native camera with `IS_TURN_OFF_CALL_SERVICE=true`,
comparison disabled and liveness mode NONE. This is SDK capture/quality guidance,
NOT proof that Face Matching or Liveness passed. The customer static-selfie flow
now uses the existing Flutter oval camera on Android too, as requested. The native
SDK integration is retained but not selected by that flow. The accepted image still
needs explicit consent before the unchanged backend POST.

`verifyPortrait` is implemented for Face Matching + iBeta Liveness through a
backend proxy: IS_ENABLE_COMPARE=true, CHECK_LIVENESS_FACE=iBETA and
IS_TURN_OFF_CALL_SERVICE=false. It requires consent, an expiring app session, a
comparison-image provider hash, client_session, challenge and explicit same-origin
HTTPS URLs for upload, compare, liveness, masked-face and SDK logging. No HTTP route
or broker DTO was invented. This mode is NOT enabled in the current customer UI.

Both methods distinguish cancellation/incomplete LAST_STEP from Done, check native
errors/network problems and enforce one activity at a time. Only output files
within app-owned directories and created during that request are eligible for
cleanup; only named files are deleted, with no recursive deletion. SDK result JSON
stays in memory; no credentials, URLs, images or raw results are logged by the bridge.

The Dart adapter preserves raw matching/liveness evidence, including failure JSON,
without interpreting it as HOP_LE. Missing evidence, cancellation during verification
or native processing errors are uncertain; the same SDK session cannot be resent.
The existing Cubit/repository and server-confirmed HOP_LE / CHO_XAC_MINH remain the
source of final document status. SDK Done alone never means identity approved.

## Why live SDK verification still requires server work

Pages 19 and 27 require ACCESS_TOKEN (Bearer), TOKEN_ID and TOKEN_KEY for direct
provider calls. No short-lived credential exchange or Android license mechanism is
documented in this PDF. These backend credentials must not be shipped in Dart,
BuildConfig, assets, local.properties, manifest, dart-defines or MethodChannel args.

The guide supports custom service URLs (page 36). The safe integration option is a
group-approved, authenticated HTTPS SDK proxy that:

1. Holds all three VNPT credentials exclusively on the server and strips/replaces
   mobile auth before forwarding requests. SDK token-id/token-key stay unset.
2. Issues a short-lived, single-use APP session bound to the authenticated customer,
   exact CCCD, challenge and client_session. It must enforce expiry/replay prevention
   server-side, not trust a mobile-supplied expiry.
3. Supplies the comparison-image VNPT hash after securely associating it with the
   stored front CCCD, rather than letting the client choose a different document.
4. Supports the SDK's actual multipart/JSON requests and response envelopes and
   suppresses sensitive request/response logging.
5. Verifies provider results and their session/challenge binding, saves document
   status and exposes readback/finalization for the same document. Client result
   strings or scores must not become authoritative approval evidence.

The current source contract has only `POST /api/giay-to/{id}/vnpt-xac-minh` with
`selfieBase64`; it cannot ingest SDK near/far/3D evidence or finalize a mobile SDK
session. It performs static-image provider liveness. Sending only an SDK photo to
that endpoint does not turn it into iBeta SDK validation. No backend modification
or unapproved provider call was made to bypass this missing contract.

The proxy mode is preparatory: vendor acceptance with empty token-id/token-key,
SDK host overrides, entitlement/license and all actual network calls still need
confirmation with VNPT/the group and an explicitly approved device test.

## Build and test scope

Gradle references both original AARs in place and declares page-8 dependencies,
viewBinding, `.bic` noCompress and the two documented JNI keep rules. No Flutter
package was added. The PDF lists google/Maven Central/jcenter/JitPack; this change
does not enable deprecated repositories or an unreviewed mirror. Dependency
resolution and Android resource/manifest merging are not proven by Dart analysis
or the source-only Kotlin compiler check. Three dependencies were absent from the
inspected cache (constraintlayout, zxing and lottie); normal flutter run may need
their downloads. If zxing is unavailable from the existing repositories, obtain an
approved artifact/repository from the group instead of silently substituting SDKs.

The debug preview entry point has a separate native-SDK capture button that does
not initialize app API clients or supply provider credentials. The user runs it:

```powershell
flutter run --no-pub -d R5GL66JBAEA -t lib/selfie_camera_preview.dart
```

Close the initial Flutter oval preview to reach “Mở camera VNPT SDK (không gửi ảnh)”.
This is native capture only. Do not label it a successful live-provider test.

Source-only Kotlin compilation of MainActivity and the bridge against the actual
AAR classes, Android 36 and Flutter embedding passed. This did not run Gradle,
resolve new artifacts, package an APK or install anything on the phone.

No APK build/install or device run was executed by Codex. Runtime camera behavior,
SDK dependency resolution and real Face Matching/iBeta responses remain unverified.

## Validation and files

- Retake widget regression: PASS (1 targeted test); the other 7 previously passing
  camera tests were not rerun. The fix pumps the layout after scrolling, targets
  the actual TextButton.icon ancestor, and explicitly asserts reopened camera state
  instead of waiting for an indeterminate loader with pumpAndSettle.
- SDK MethodChannel tests: 11/11 PASS, synthetic bytes and mock platform channel
  only. They cover offline capture, consent, expiring/same-origin proxy inputs,
  failure evidence, uncertain results, duplicate sessions and concurrent launches.
- Scoped Dart analysis: PASS; source-only Kotlin compilation: PASS.
- No live provider, APK, install or Samsung UI evidence is claimed.

Created: `VnptPortraitChannel.kt`, `services/vnpt_portrait_sdk.dart`,
`test/vnpt_portrait_sdk_test.dart`, `android/app/proguard-rules.pro`, this document.

Modified: `android/app/build.gradle.kts`, `MainActivity.kt`, the existing
`vnpt_verification_panel.dart`, `lib/selfie_camera_preview.dart`, the one retake
test in `test/selfie_camera_page_test.dart`, and `VNPT_EKYC_FLUTTER.md`.

No new Bloc/Cubit or route was added in this SDK change. Existing components and
backend state handling were reused; no Flutter package was added. Android-only
dependencies come from the supplied guide.
