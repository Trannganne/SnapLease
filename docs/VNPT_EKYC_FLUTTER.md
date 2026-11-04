# VNPT eKYC Flutter / LOCAL handoff

Updated 2026-11-04 against backend commit 03454384aea1aeceae733dd7537bb07ab2800b21.
The clean reference worktree was fast-forwarded from 41018f1 on its existing local
branch using origin/feature/backend-schema33-handoff. No commit or push was made.

## Oval front-camera capture (2026-11-04)

The static-selfie flow now selects the Flutter oval camera on Android and other
platforms. The supplied VNPT Portrait Kotlin/MethodChannel integration is retained
but not used by this flow. See [VNPT_ANDROID_SDK.md](VNPT_ANDROID_SDK.md) for the SDK
inspection and missing secure broker/finalization contract. No SDK live-provider
result has been verified.

The original oval UI after reviewing/saving both OCR sides uses the embedded
front camera at `/identity-verification/selfie`, reusing `camera`, the SnapLease
theme, AppText and PrimaryButton. This is the selected customer selfie camera;
the backend API contract remains unchanged.

- A proportional live preview, oval alignment guide and lighting/open-eye guidance.
- Manual capture, full-image review, retake, accept and cancel. The oval is a guide;
  the submitted photo is not cropped to an oval or stretched.
- The existing image validation and temporary-file cleanup are shared by both
  capture adapters. Only the accepted photo returns to the existing VNPT Cubit.
- Camera resources are released for review, Back, backgrounding and page disposal;
  resuming or retaking opens the front camera again. Permission errors allow retry.
- Capture/accept never submits a request. Existing consent, duplicate-attempt
  protection and backend-authoritative HOP_LE / CHO_XAC_MINH remain in place.
- No face detector is installed (the existing ML Kit plugins handle text/barcodes).
  The oval never turns into a fabricated face-detected or liveness-success signal.

For a Samsung UI-only run, use the debug preview entry point. This does not start
the normal app's API clients, authentication, push registration or provider flow:

```powershell
flutter run --no-pub -d R5GL66JBAEA -t lib/selfie_camera_preview.dart
```

The preview opens the real front camera and supports review/retake/accept, then
discards the accepted image without transmitting it. No app-data reset, clean,
standalone APK build, backend operation or package installation is needed.

### Real SDK liveness: unresolved prerequisites

The supplied SDK and guide were subsequently located outside the trial repo at the
user's original `vnpt-android-sdk` paths and read without editing. The AAR and model
assets are present; SDK entitlement, safe mobile auth and server-side evidence
binding remain unresolved. See the SDK document above for the current findings.

VNPT's [official integration overview](https://ekyc.vnpt.vn/vi/technology) describes
separate Mobile SDK and API integration options. Its [camera anti-spoofing overview](https://vnpt.vn/gioi-thieu/tin-tuc/vnpt-ekyc-chia-khoa-an-toan-cho-giao-dich-so-trong-ky-nguyen-tri-tue-nhan-tao.html)
describes collecting camera/movement data for server analysis. An oval plus a still
photo does not implement that SDK pipeline.

Before adding it, obtain the approved Android SDK/version and guide, required
assets/dependencies and ABI/minSdk compatibility, tenant entitlement/license and
any package/signing registration VNPT requires. Confirm a safe mobile session/auth
mechanism (never embed the three backend credentials), and how the backend verifies
SDK evidence. The current contract accepts only `selfieBase64`, not SDK attestations
or video. The supplied AARs are referenced in place; no SDK was downloaded and no
APK was built or installed by this work.

### Shared API: prepared, not contacted

After explicit approval, use the normal app entry point with the proposed URL:

```powershell
flutter run --no-pub -d R5GL66JBAEA -t lib/main.dart --dart-define=BASE_URL=https://desktop-6vepq83.tail395f37.ts.net --dart-define=VNPT_EKYC_ENABLED=true
```

This command is documentation only. API availability, authentication/tenant and
eKYC permissions on the shared server still need confirmation. Sign in to the
shared environment before testing; an existing LOCAL session is not evidence of
shared-server access. Obtain approval before connectivity checks or transmitting
CCCD/selfie. No shared API request was made during this UI work.

## API and backend decisions

| Operation | Contract |
| --- | --- |
| Upload CCCD | POST /api/giay-to; existing two image data URLs and profile fields |
| Confirm profile | POST /api/khach-thue/xac-nhan-danh-tinh; existing eight fields, ISO dates |
| Verify VNPT | POST /api/giay-to/{id}/vnpt-xac-minh; JSON containing only selfieBase64, a JPEG/PNG data URL |
| Read current status | GET /api/giay-to/cua-toi; select exact maGiayTo |
| Read saved images | GET /api/giay-to/anh/{fileName}; authenticated same-origin only |

The new verification response contains maGiayTo, ketQuaXacMinhTuDong, doTinCayOcr,
diemSoKhuonMat, diemSoSong, liveness and trangThaiXacMinh. Document GET still
provides the seven nullable provider summary fields, including provider/reference/time.

The backend performs three image uploads, OCR, face comparison and static-image
liveness (six provider requests). DAT requires:

- OCR document number matching the saved CCCD.
- Face response MATCH and score >= the configured threshold (default 0.80).
- Provider liveness=success AND is_eye_open=yes.

Only the backend sets HOP_LE after these checks and the unique-CCCD ownership check.
Failed checks normally leave CHO_XAC_MINH. Flutter does not infer approval from DAT,
face/OCR scores or diemSoSong; trangThaiXacMinh is authoritative.

## Liveness boundary

The backend uploads a single selfie and sends its provider hash to face/liveness.
It accepts no client liveness flag, video or signed SDK result. DiemSoSong is a
backend-generated binary summary, not an independently calibrated confidence score.

Flutter captures a still photo through the front camera with an oval alignment
guide on Android as well. No SDK method is called by this selfie flow. Static API
integration is supported by the source contract. The native iBeta verification
bridge requires the secure proxy/session and backend evidence binding described in
VNPT_ANDROID_SDK.md; real SDK liveness is not yet verified or certified.

The source handoff still records an earlier provider OCR HTTP 400. Offline success
does not establish that the trial tenant now accepts the real OCR request.

## Flutter behavior

- Existing front/back OCR and QR extraction remain in place for the eight fields.
- VNPT_EKYC_ENABLED defaults to false. No real provider POST was made in this task.
- The selfie panel requires capture and explicit transmission consent. Temporary
  camera copies are removed after reading; session changes clear transient state.
- Images must be decodable JPEG/PNG, <=5 MiB, short side >=600 px, long side >=900 px.
  Existing saved images are checked before spending quota; no duplicate document upload.
- HOP_LE displays identity verification success immediately, including the parent
  page header. CHO_XAC_MINH displays pending staff processing.
- A successful POST can supply HOP_LE even if GET readback fails; any later
  successful GET overrides the prior POST status. Reopening reads current status.
- Recorded/uncertain attempts block resubmission. Following any attempted POST,
  the client performs GET readback only, never an automatic POST retry.
- The in-memory attempt guard survives panel reopenings in the same app/session;
  inspect backend state before another approved attempt after an app restart.
- Request-specific receive timeout stays five minutes, sufficient for six default
  45-second provider requests plus margin. Revisit only if runtime timeouts differ.

## LOCAL preparation and remaining approval

Target API: http://127.0.0.1:5003. Container environment is now Schema33Sandbox;
the active database was read-only verified as RentalCameraDb30_Test.
Current Vnpay.Enabled=true and Vnpay.FakeTrial=false were verified and not changed.

Both ASPNETCORE_ENVIRONMENT and DOTNET_ENVIRONMENT are pinned to Schema33Sandbox.
The existing private file is mounted read-only under the Sandbox filename in the new
container, without editing or copying it on the host. The private-runtime children
are bound directly at their existing container paths, avoiding a host mountpoint file.
The new container has the required HTTPS auth-link override. Every Vnpay value,
callback URL, secret and original host source for keys/storage/PDF was preserved.

The initial deployment baseline had both VNPT gates false and no VNPT credentials.
The later approved private-file activation is recorded separately in
`VNPT_PRIVATE_FILE_ACTIVATION.json` in the LOCAL preparation directory. This UI task
does not inspect or change runtime gates or credentials. Credentials must never
appear in chat, logs, command arguments or dart-defines.

An isolated .NET 8 Linux publish is complete. Deployment review:
D:/KhoaLuan/schema30-trial/runtime/schema33-phone/vnpt-ekyc-0345438-local-prep-20261104T024035Z/DEPLOY_REVIEW.md

The approved API switch is complete; health and Swagger VNPT-route checks passed.
The old API is retained for rollback. SQL containers, DB, volumes, existing keys,
storage and PDF files were preserved. No backup, migration, provider call, APK build,
install or flutter run was executed. No old vnpay-preserve-proposal patch was applied. Schema33TrialGuard,
QueryDR, code 07 and payment business logic were not edited.

GET /api/health and Swagger have passed after deployment. Before a phone run,
confirm the existing phone ADB reverse mapping for 5003 without removing mappings.
Use the existing app installation and data:

```powershell
flutter run --no-pub -d R5GL66JBAEA --dart-define=BASE_URL=http://127.0.0.1:5003
```

Add --dart-define=VNPT_EKYC_ENABLED=true only for the explicitly approved VNPT test.
No uninstall, clear-data, Flutter clean or standalone APK install is needed.

## Files changed in this update

Under lib/features/identity_verification/:

- models/vnpt_ekyc.dart: map new diemSoSong response field.
- data/vnpt_verification_repository.dart: update six-call timeout explanation.
- bloc/vnpt_verification_cubit.dart: latest server status and POST/GET precedence.
- bloc/identity_verification_event.dart: server-status update event.
- bloc/identity_verification_bloc.dart: apply status only to the matching saved ID.
- presentation/widgets/vnpt_verification_panel.dart: HOP_LE/pending UI, progress,
  truthful static-liveness copy and parent status callback.
- presentation/identity_verification_page.dart: reflect backend status immediately.
- presentation/widgets/security_card.dart: remove staff-only claim when VNPT is enabled.

Also updated test/vnpt_ekyc_test.dart, test/account_identity_test.dart and this document.
The earlier backend-contract update added no route or package. The later camera
and native SDK additions are documented above and in VNPT_ANDROID_SDK.md.

## Evidence

- 49 related offline Flutter tests PASS (VNPT + account/identity).
- 1 flagged OCR-to-selfie and parent HOP_LE refresh test PASS.
- Scoped flutter analyze: No issues found.
- Isolated backend Release build/publish: 0 warnings, 0 errors; SDK 8.0.425.
- VNPT backend regression PASS with a synthetic in-memory provider only.
- Real VNPT, Android camera/runtime and post-deploy VNPay behavior remain untested.
