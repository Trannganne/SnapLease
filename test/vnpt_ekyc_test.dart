import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/features/identity_verification/bloc/vnpt_verification_cubit.dart';
import 'package:rentcam/features/identity_verification/data/identity_verification_repository.dart';
import 'package:rentcam/features/identity_verification/data/vnpt_verification_repository.dart';
import 'package:rentcam/features/identity_verification/models/vnpt_ekyc.dart';
import 'package:rentcam/features/identity_verification/presentation/widgets/vnpt_verification_panel.dart';
import 'package:rentcam/features/identity_verification/presentation/selfie_camera_page.dart';
import 'package:rentcam/features/identity_verification/services/vnpt_selfie_capture.dart';

// All images and identifiers below are synthetic. Every HTTP request is resolved
// or rejected by an interceptor before reaching an HTTP adapter.
Uint8List png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

class OfflineApi {
  final Dio dio = Dio();
  final requests = <RequestOptions>[];
  final Uint8List image;
  String? outcome;
  String documentStatus = 'CHO_XAC_MINH';
  double? liveScore;
  FutureOr<Object?> Function(RequestOptions)? handle;

  OfflineApi(this.image) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests.add(request);
          try {
            final value =
                handle == null
                    ? defaultResponse(request)
                    : await handle!(request);
            handler.resolve(
              value is Response
                  ? value
                  : Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: value,
                  ),
            );
          } catch (error) {
            handler.reject(
              error is DioException
                  ? error
                  : DioException(
                    requestOptions: request,
                    type: DioExceptionType.unknown,
                  ),
            );
          }
        },
      ),
    );
  }

  Map<String, Object?> document({String id = 'OFFLINE_DOC', String? status}) =>
      {
        'maGiayTo': id,
        'loaiGiayTo': 'CCCD',
        'trangThaiXacMinh': status ?? documentStatus,
        'matTruocUrl': '/api/giay-to/anh/offline-front.png',
        'matSauUrl': '/api/giay-to/anh/offline-back.png',
        'nhaCungCapXacMinh': outcome == null ? null : 'VNPT_EKYC',
        'maThamChieuXacMinh': outcome == null ? null : 'OFFLINE_REFERENCE',
        'ketQuaXacMinhTuDong': outcome,
        'doTinCayOcr': outcome == null ? null : 0.95,
        'diemSoKhuonMat': outcome == null ? null : 0.92,
        'diemSoSong': liveScore,
        'xacMinhTuDongLucUtc': outcome == null ? null : '2030-01-01T00:00:00Z',
      };

  Map<String, Object?> result() => {
    'maGiayTo': 'OFFLINE_DOC',
    'ketQuaXacMinhTuDong': 'DAT',
    'doTinCayOcr': 0.95,
    'diemSoKhuonMat': 0.92,
    'diemSoSong': 1,
    'liveness': 'DAT',
    'trangThaiXacMinh': 'HOP_LE',
  };

  Object defaultResponse(RequestOptions request) {
    if (request.method == 'GET' && request.path == '/api/giay-to/cua-toi') {
      return [document()];
    }
    if (request.method == 'GET' &&
        request.path.startsWith('/api/giay-to/anh/')) {
      return image;
    }
    if (request.method == 'POST' && request.path.endsWith('/vnpt-xac-minh')) {
      outcome = 'DAT';
      documentStatus = 'HOP_LE';
      liveScore = 1;
      return result();
    }
    throw StateError('Unexpected offline route');
  }

  VnptVerificationRepository get repository =>
      VnptVerificationRepository(dio: dio, enabled: true);
  int get posts => requests.where((r) => r.method == 'POST').length;
}

DioException httpError(RequestOptions request, int status, Object data) =>
    DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: request,
        statusCode: status,
        data: data,
      ),
    );

class OfflineCamera extends ImagePicker {
  XFile? photo;
  ImageSource? requestedSource;
  CameraDevice? requestedCamera;
  bool? requestedMetadata;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    requestedSource = source;
    requestedCamera = preferredCameraDevice;
    requestedMetadata = requestFullMetadata;
    return photo;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List image;
  late VnptImage selfie;
  late OfflineApi api;

  setUpAll(() {
    image = png(600, 900);
    selfie = VnptImage.fromBytes(image);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenStorage.saveToken('offline-session-A');
    api = OfflineApi(image);
  });

  VnptVerificationCubit cubit({Future<VnptImage?> Function()? capture}) {
    final value = VnptVerificationCubit(
      documentId: 'OFFLINE_DOC',
      repository: api.repository,
      capture: capture ?? () async => selfie,
    );
    addTearDown(value.close);
    return value;
  }

  Future<void> ready(VnptVerificationCubit value) async {
    await value.load();
    await value.captureSelfie();
    value.setConsent(true);
    expect(value.state.canSubmit, isTrue);
  }

  test(
    'DTO maps seven nullable summary fields and keeps staff approval separate',
    () {
      var document = VnptDocument.fromJson(api.document());
      expect(document.provider, isNull);
      expect(document.referenceId, isNull);
      expect(document.automaticOutcome, isNull);
      expect(document.ocrConfidence, isNull);
      expect(document.faceScore, isNull);
      expect(document.livenessScore, isNull);
      expect(document.verifiedAtUtc, isNull);
      api.outcome = 'CAN_DUYET';
      document = VnptDocument.fromJson(api.document());
      expect(document.provider, 'VNPT_EKYC');
      expect(document.referenceId, 'OFFLINE_REFERENCE');
      expect(document.ocrConfidence, 0.95);
      expect(document.faceScore, 0.92);
      expect(document.livenessScore, isNull);
      expect(document.verifiedAtUtc?.isUtc, isTrue);
      expect(document.staffStatus, 'CHO_XAC_MINH');
      expect(document.canVerify, isFalse);
      final response = VnptVerificationResult.fromJson(api.result());
      expect(response.liveness, 'DAT');
      expect(response.livenessScore, 1);
      expect(response.staffStatus, 'HOP_LE');
    },
  );

  test(
    'image gate accepts portrait/landscape JPEG/PNG and rejects invalid inputs',
    () {
      expect(selfie.contentType, 'image/png');
      expect(selfie.dataUrl, startsWith('data:image/png;base64,'));
      expect(VnptImage.fromBytes(png(900, 600)).contentType, 'image/png');
      final jpeg = VnptImage.fromBytes(
        Uint8List.fromList(img.encodeJpg(img.Image(width: 900, height: 600))),
      );
      expect(jpeg.contentType, 'image/jpeg');
      for (final invalid in [
        Uint8List(0),
        Uint8List.fromList([1, 2, 3]),
        Uint8List(VnptImage.maximumBytes + 1),
        png(599, 900),
        png(600, 899),
      ]) {
        expect(() => VnptImage.fromBytes(invalid), throwsA(isA<VnptFailure>()));
      }
    },
  );

  test(
    'live gate prevents POST even if repository is called directly',
    () async {
      final repository = VnptVerificationRepository(
        dio: api.dio,
        enabled: false,
      );
      await expectLater(
        repository.verify(
          documentId: 'OFFLINE_DOC',
          selfie: selfie,
          sessionToken: 'offline-session-A',
        ),
        throwsA(isA<VnptFailure>()),
      );
      expect(api.requests, isEmpty);
    },
  );

  test(
    'verify matches source route/body, pins Bearer session, and uses its own timeout',
    () async {
      final response = await api.repository.verify(
        documentId: 'OFFLINE_DOC',
        selfie: selfie,
        sessionToken: 'offline-session-A',
      );
      expect(response.automaticOutcome, 'DAT');
      final request = api.requests.single;
      expect(request.path, '/api/giay-to/OFFLINE_DOC/vnpt-xac-minh');
      expect(request.data, {'selfieBase64': selfie.dataUrl});
      expect(request.headers['Authorization'], 'Bearer offline-session-A');
      expect(request.extra[ApiClient.boundSession], isTrue);
      expect(request.receiveTimeout, const Duration(minutes: 5));
      expect(request.sendTimeout, const Duration(seconds: 60));
    },
  );

  test(
    'selfie uses the front camera and removes its temporary copy on success/error',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'snaplease-offline-selfie-',
      );
      addTearDown(directory.delete);
      final camera = OfflineCamera();
      final capture = VnptSelfieCapture(picker: camera);
      expect(await capture.capture(), isNull);
      for (final valid in [true, false]) {
        final file = File('${directory.path}/camera-copy.png');
        await file.writeAsBytes(valid ? image : [1, 2, 3]);
        camera.photo = XFile(file.path);
        if (valid) {
          expect((await capture.capture())?.contentType, 'image/png');
        } else {
          await expectLater(capture.capture(), throwsA(isA<VnptFailure>()));
        }
        expect(await file.exists(), isFalse);
      }
      expect(camera.requestedSource, ImageSource.camera);
      expect(camera.requestedCamera, CameraDevice.front);
      expect(camera.requestedMetadata, isFalse);
      expect(api.requests, isEmpty);
    },
  );

  test(
    'load targets the selected document, never assumes newest means correct',
    () async {
      api.handle =
          (_) => [api.document(id: 'OTHER_OFFLINE_DOC'), api.document()];
      expect(
        (await api.repository.loadDocument(
          documentId: 'OFFLINE_DOC',
          sessionToken: 'offline-session-A',
        )).id,
        'OFFLINE_DOC',
      );
      expect(api.posts, 0);
    },
  );

  test(
    'stored image check never sends credentials to an absolute or escaped URL',
    () async {
      for (final path in [
        'https://outside.example.invalid/api/giay-to/anh/x.png',
        '/api/giay-to/anh/..%2Fprivate.png',
        '/api/giay-to/anh/x.png?redirect=1',
      ]) {
        final document = VnptDocument.fromJson({
          ...api.document(),
          'matTruocUrl': path,
        });
        await expectLater(
          api.repository.validateStoredImages(
            document: document,
            sessionToken: 'offline-session-A',
          ),
          throwsA(isA<VnptFailure>()),
        );
      }
      expect(api.requests, isEmpty);
    },
  );

  test(
    'eKYC upload validates both CCCD images before creating a document',
    () async {
      final repository = IdentityVerificationRepository(
        dio: api.dio,
        vnptEkycEnabled: true,
      );
      await expectLater(
        repository.uploadIdentityDocuments(
          frontImage: XFile.fromData(image),
          backImage: XFile.fromData(png(599, 900)),
          cccd: 'OFFLINE_ID',
          hoTen: 'Offline name',
        ),
        throwsA(isA<IdentityRequestFailure>()),
      );
      expect(api.requests, isEmpty);
      api.handle =
          (request) => Response(
            requestOptions: request,
            statusCode: 201,
            data: {'maGiayTo': 'OFFLINE_DOC'},
          );
      await repository.uploadIdentityDocuments(
        frontImage: XFile.fromData(image),
        backImage: XFile.fromData(image),
        cccd: 'OFFLINE_ID',
        hoTen: 'Offline name',
      );
      final body = api.requests.single.data as Map;
      expect(body['MatTruocUrl'], startsWith('data:image/png;base64,'));
      expect(body['MatSauUrl'], startsWith('data:image/png;base64,'));
    },
  );

  test(
    'consent and selfie are required; concurrent submits make one POST then read back',
    () async {
      final value = cubit();
      await value.load();
      await value.verify();
      expect(api.posts, 0);
      await value.captureSelfie();
      await value.verify();
      expect(api.posts, 0);
      value.setConsent(true);
      final started = Completer<void>();
      final response = Completer<Object?>();
      api.handle = (request) {
        if (request.method == 'POST') {
          started.complete();
          return response.future;
        }
        return api.defaultResponse(request);
      };
      final first = value.verify();
      await started.future;
      await value.verify();
      expect(api.posts, 1);
      api.outcome = 'DAT';
      api.documentStatus = 'HOP_LE';
      api.liveScore = 1;
      response.complete(api.result());
      await first;
      expect(value.state.phase, VnptPhase.complete);
      expect(value.state.document?.staffStatus, 'HOP_LE');
      expect(value.state.documentStatus, 'HOP_LE');
      expect(value.state.document?.automaticOutcome, 'DAT');
      expect(value.state.document?.livenessScore, 1);
      expect(value.state.result?.liveness, 'DAT');
      expect(value.state.selfie, isNull);
      expect(value.state.consent, isFalse);
      expect(api.requests.last.method, 'GET');
      expect(api.requests.last.path, '/api/giay-to/cua-toi');
      await value.verify();
      expect(api.posts, 1);
    },
  );

  test(
    'every recorded outcome and final staff decision prevents new capture/POST',
    () async {
      for (final outcome in [
        'CHO_XU_LY',
        'DAT',
        'CAN_DUYET',
        'KHONG_DAT',
        'LOI_NHA_CUNG_CAP',
        'FUTURE_RESULT',
      ]) {
        api.outcome = outcome;
        final value = cubit();
        await value.load();
        await value.captureSelfie();
        value.setConsent(true);
        await value.verify();
        expect(value.state.canCapture, isFalse);
        expect(value.state.selfie, isNull);
      }
      api.outcome = null;
      for (final status in ['HOP_LE', 'TU_CHOI']) {
        api.handle = (_) => [api.document(status: status)];
        final value = cubit();
        await value.load();
        expect(value.state.canCapture, isFalse);
      }
      expect(api.posts, 0);
    },
  );

  test('fresh read detects another result before spending quota', () async {
    final value = cubit();
    await ready(value);
    api.outcome = 'CHO_XU_LY';
    await value.verify();
    expect(api.posts, 0);
    expect(value.state.phase, VnptPhase.complete);
    expect(value.state.selfie, isNull);
  });

  test(
    'invalid stored image stops before POST and does not recreate the document',
    () async {
      final value = cubit();
      await ready(value);
      final invalid = png(599, 900);
      api.handle =
          (r) =>
              r.path.startsWith('/api/giay-to/anh/')
                  ? invalid
                  : api.defaultResponse(r);
      await value.verify();
      expect(api.posts, 0);
      expect(value.state.message, contains('không tải lại giấy tờ trùng số'));
    },
  );

  test(
    'provider failure reads saved result and never retries or exposes error bodies',
    () async {
      final value = cubit();
      await ready(value);
      api.handle = (request) {
        if (request.method == 'POST') {
          api.outcome = 'LOI_NHA_CUNG_CAP';
          throw httpError(request, 502, {
            'code': 'VNPT_PROVIDER_ERROR',
            'loi': 'PRIVATE_PROVIDER_BODY',
          });
        }
        return api.defaultResponse(request);
      };
      await value.verify();
      expect(value.state.document?.automaticOutcome, 'LOI_NHA_CUNG_CAP');
      expect(value.state.message, isNot(contains('PRIVATE_PROVIDER_BODY')));
      expect(value.state.selfie, isNull);
      await value.captureSelfie();
      await value.verify();
      expect(api.posts, 1);
    },
  );

  test(
    'timeout remains blocked across reload/reopen until a recorded result is found',
    () async {
      final value = cubit();
      await ready(value);
      var submitted = false;
      var readbackFails = true;
      api.handle = (request) {
        if (request.method == 'POST') {
          submitted = true;
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.receiveTimeout,
          );
        }
        if (submitted && readbackFails) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
          );
        }
        return api.defaultResponse(request);
      };
      await value.verify();
      expect(value.state.uncertain, isTrue);
      expect(value.state.canSubmit, isFalse);
      expect(value.state.selfie, isNull);
      readbackFails = false;
      await value.load();
      expect(value.state.uncertain, isTrue);
      final reopened = cubit();
      await reopened.load();
      expect(reopened.state.uncertain, isTrue);
      await reopened.captureSelfie();
      await reopened.verify();
      expect(api.posts, 1);
      api.outcome = 'CHO_XU_LY';
      await reopened.load();
      expect(reopened.state.document?.automaticOutcome, 'CHO_XU_LY');
      expect(reopened.state.canSubmit, isFalse);
    },
  );

  test(
    'known disabled response is safe to refresh; an unknown 503 remains uncertain',
    () async {
      for (final known in [true, false]) {
        await TokenStorage.saveToken('offline-session-A');
        final value = cubit();
        await ready(value);
        api.handle = (request) {
          if (request.method == 'POST') {
            throw httpError(
              request,
              503,
              known
                  ? {'code': 'VNPT_EKYC_DISABLED'}
                  : 'unknown gateway response',
            );
          }
          return api.defaultResponse(request);
        };
        await value.verify();
        expect(value.state.uncertain, !known);
        expect(value.state.canCapture, known);
      }
    },
  );

  test(
    'malformed successful response requires readback and cannot trigger another POST',
    () async {
      final value = cubit();
      await ready(value);
      api.handle =
          (request) =>
              request.method == 'POST'
                  ? {'success': true}
                  : api.defaultResponse(request);
      await value.verify();
      expect(value.state.uncertain, isTrue);
      await value.verify();
      expect(api.posts, 1);
    },
  );

  test(
    'session change discards a late selfie without sending images',
    () async {
      final pending = Completer<VnptImage?>();
      final value = cubit(capture: () => pending.future);
      await value.load();
      final capture = value.captureSelfie();
      await TokenStorage.saveToken('offline-session-B');
      pending.complete(selfie);
      await capture;
      expect(value.state.phase, VnptPhase.sessionEnded);
      expect(value.state.selfie, isNull);
      expect(api.posts, 0);
    },
  );

  test(
    'session change cancels verification and cannot restore old profile/results',
    () async {
      final value = cubit();
      await ready(value);
      final started = Completer<void>();
      final response = Completer<Object?>();
      api.handle = (request) {
        if (request.method == 'POST') {
          started.complete();
          return response.future;
        }
        return api.defaultResponse(request);
      };
      final verification = value.verify();
      await started.future;
      await TokenStorage.saveToken('offline-session-B');
      response.complete(api.result());
      await verification;
      expect(value.state.phase, VnptPhase.sessionEnded);
      expect(value.state.selfie, isNull);
      expect(value.state.result, isNull);
      expect(value.state.document, isNull);
      expect(
        api.requests
            .where((r) => r.method == 'POST')
            .single
            .headers['Authorization'],
        'Bearer offline-session-A',
      );
      expect(
        api.requests.any(
          (r) => r.headers['Authorization'] == 'Bearer offline-session-B',
        ),
        isFalse,
      );
    },
  );

  test(
    'POST HOP_LE stays authoritative when readback fails; later GET can change it',
    () async {
      final value = cubit();
      await ready(value);
      var submitted = false;
      api.handle = (request) {
        if (request.method == 'POST') {
          submitted = true;
          return api.result();
        }
        if (submitted) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
          );
        }
        return api.defaultResponse(request);
      };
      await value.verify();
      expect(value.state.documentStatus, 'HOP_LE');
      expect(value.state.document?.staffStatus, 'CHO_XAC_MINH');
      expect(value.state.canSubmit, isFalse);
      api.handle = api.defaultResponse;
      api.outcome = 'DAT';
      // A newer server response always wins over a previous success response.
      await value.load();
      expect(value.state.documentStatus, 'CHO_XAC_MINH');
      expect(api.posts, 1);
    },
  );

  test(
    'DAT and high scores never approve a document whose server status is pending',
    () async {
      final value = cubit();
      await ready(value);
      api.handle = (request) {
        if (request.method == 'POST') {
          api.outcome = 'DAT';
          api.liveScore = 1;
          return {...api.result(), 'trangThaiXacMinh': 'CHO_XAC_MINH'};
        }
        return api.defaultResponse(request);
      };
      await value.verify();
      expect(value.state.result?.automaticOutcome, 'DAT');
      expect(value.state.result?.livenessScore, 1);
      expect(value.state.documentStatus, 'CHO_XAC_MINH');
      expect(value.state.canSubmit, isFalse);
    },
  );

  test(
    'reopening reads automatic HOP_LE without another verification POST',
    () async {
      api.outcome = 'DAT';
      api.documentStatus = 'HOP_LE';
      api.liveScore = 1;
      final value = cubit();
      await value.load();
      expect(value.state.documentStatus, 'HOP_LE');
      expect(value.state.canCapture, isFalse);
      expect(api.posts, 0);
    },
  );

  for (final status in ['HOP_LE', 'CHO_XAC_MINH']) {
    testWidgets('DAT UI obeys backend status $status instead of scores', (
      tester,
    ) async {
      api.outcome = 'DAT';
      api.documentStatus = status;
      api.liveScore = 1;
      final value = cubit();
      await tester.runAsync(value.load);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BlocProvider.value(
                value: value,
                child: const VnptVerificationContent(),
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Xác minh danh tính thành công.'),
        status == 'HOP_LE' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Đang chờ nhân viên xử lý.'),
        status == 'CHO_XAC_MINH' ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('Khung oval chỉ hỗ trợ căn chỉnh'),
        findsOneWidget,
      );
      expect(api.posts, 0);
    });
  }

  for (final outcome in [
    'CAN_DUYET',
    'KHONG_DAT',
    'LOI_NHA_CUNG_CAP',
    'CHO_XU_LY',
  ]) {
    testWidgets(
      'panel renders $outcome without claiming liveness or identity approval',
      (tester) async {
        api.outcome = outcome;
        final value = cubit();
        await tester.runAsync(value.load);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BlocProvider.value(
                  value: value,
                  child: const VnptVerificationContent(),
                ),
              ),
            ),
          ),
        );
        expect(
          find.textContaining('Khung oval chỉ hỗ trợ căn chỉnh'),
          findsOneWidget,
        );
        expect(find.text('Gửi đối chiếu VNPT'), findsNothing);
        expect(find.text('Chụp chân dung'), findsNothing);
        if (outcome == 'CAN_DUYET') {
          expect(find.text('Đang chờ nhân viên xử lý.'), findsOneWidget);
        }
        expect(api.posts, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Android static selfie uses Flutter route and preserves consent and POST bytes',
    (tester) async {
      const sdkChannel = MethodChannel('vn.rentcam.rentcam/vnpt_portrait');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      int sdkCalls = 0;
      messenger.setMockMethodCallHandler(sdkChannel, (_) async {
        sdkCalls++;
        throw PlatformException(code: 'SDK_MUST_NOT_BE_USED');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(sdkChannel, null));

      // Resolve every app request before the HTTP adapter; never contact an API.
      final interceptor = InterceptorsWrapper(
        onRequest: (request, handler) {
          api.requests.add(request);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: api.defaultResponse(request),
            ),
          );
        },
      );
      ApiClient.instance.interceptors.insert(0, interceptor);
      addTearDown(() => ApiClient.instance.interceptors.remove(interceptor));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, _) => const Scaffold(
                  body: SingleChildScrollView(
                    child: VnptVerificationPanel(documentId: 'OFFLINE_DOC'),
                  ),
                ),
          ),
          // Exercise production camera selection/result wiring, without hardware.
          GoRoute(
            path: SelfieCameraPage.routePath,
            builder:
                (context, _) => Scaffold(
                  body: TextButton(
                    onPressed: () => context.pop(selfie),
                    child: const Text('Accept synthetic selfie'),
                  ),
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      final value =
          tester
              .element(find.byType(VnptVerificationContent))
              .read<VnptVerificationCubit>();
      // The provider starts its GET in the widget's fake clock. Pump that clock
      // instead of waiting in runAsync for a timer that cannot advance there.
      for (var i = 0; i < 10 && value.state.phase == VnptPhase.loading; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(value.state.canCapture, isTrue);
      await tester.runAsync(
        () => precacheImage(
          MemoryImage(selfie.bytes),
          tester.element(find.byType(VnptVerificationContent)),
        ),
      );
      await tester.ensureVisible(find.text('Chụp chân dung'));
      await tester.pump();
      await tester.tap(find.text('Chụp chân dung'));
      await tester.pumpAndSettle();
      expect(find.text('Accept synthetic selfie'), findsOneWidget);
      await tester.tap(find.text('Accept synthetic selfie'));
      await tester.pumpAndSettle();
      expect(value.state.selfie!.bytes, orderedEquals(image));
      expect(value.state.canSubmit, isFalse);
      expect(value.state.documentStatus, 'CHO_XAC_MINH');
      expect(api.posts, 0);
      expect(sdkCalls, 0);
      value.setConsent(true);
      await tester.runAsync(value.verify);
      await tester.pumpAndSettle();
      final post = api.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/api/giay-to/OFFLINE_DOC/vnpt-xac-minh');
      expect(post.data, {'selfieBase64': selfie.dataUrl});
      expect(sdkCalls, 0);
      expect(
        value.state.documentStatus,
        'HOP_LE',
      ); // From the synthetic server response only.
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    skip: !VnptEkycConfig.enabled,
  );

  testWidgets(
    'selfie panel requires a fresh consent before enabling submission',
    (tester) async {
      final value = cubit();
      await tester.runAsync(value.load);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BlocProvider.value(
                value: value,
                child: const VnptVerificationContent(),
              ),
            ),
          ),
        ),
      );
      ElevatedButton submit() => tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Gửi đối chiếu VNPT'),
      );
      expect(submit().onPressed, isNull);
      await value.captureSelfie();
      await tester.pump();
      expect(submit().onPressed, isNull);
      value.setConsent(true);
      await tester.pump();
      expect(submit().onPressed, isNotNull);
      await value.captureSelfie();
      await tester.pump();
      expect(submit().onPressed, isNull);
      expect(api.posts, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
