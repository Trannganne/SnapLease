import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rentcam/features/identity_verification/models/vnpt_ekyc.dart';
import 'package:rentcam/features/identity_verification/services/vnpt_portrait_sdk.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('vn.rentcam.rentcam/vnpt_portrait');
  final binding =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Uint8List image;
  late List<MethodCall> calls;
  late Future<Object?> Function(MethodCall) handle;
  int sessionNumber = 0;

  setUpAll(() {
    image = Uint8List.fromList(
      img.encodePng(img.Image(width: 600, height: 900)),
    );
  });
  setUp(() {
    calls = [];
    handle = (_) async => {'selfieBytes': image, 'serviceCallsEnabled': false};
    binding.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handle(call);
    });
  });
  tearDown(() => binding.setMockMethodCallHandler(channel, null));

  VnptPortraitSdk sdk() =>
      VnptPortraitSdk(backendBaseUrl: 'https://app.example.test');
  VnptPortraitSession session({
    Map<String, String>? urls,
    DateTime? expiresAt,
  }) => VnptPortraitSession(
    authorization: 'Bearer synthetic-app-session',
    expiresAt: expiresAt ?? DateTime.now().add(const Duration(minutes: 5)),
    comparisonImageHash: 'synthetic-document-hash',
    clientSession: 'synthetic-session',
    challengeCode: 'synthetic-challenge-${++sessionNumber}',
    gatewayUrls:
        urls ??
        {
          for (final key in [
            'upload',
            'compare',
            'liveness',
            'maskedFace',
            'log',
          ])
            key: 'https://app.example.test/sdk/$key',
        },
  );

  test(
    'native capture requests no credentials, session or provider calls',
    () async {
      final selfie = await sdk().capture();
      expect(selfie?.contentType, 'image/png');
      expect(calls.single.method, 'capturePortrait');
      expect(calls.single.arguments, isEmpty);
    },
  );
  test('cancelled local capture returns no image or verdict', () async {
    handle = (_) async => null;
    expect(await sdk().capture(), isNull);
  });
  test(
    'capture rejects a response that unexpectedly enabled services',
    () async {
      handle = (_) async => {'selfieBytes': image, 'serviceCallsEnabled': true};
      await expectLater(sdk().capture(), throwsA(isA<VnptFailure>()));
    },
  );
  test('verification requires consent before invoking native SDK', () async {
    await expectLater(
      sdk().verify(session: session(), consent: false),
      throwsA(isA<VnptFailure>()),
    );
    expect(calls, isEmpty);
  });
  test('expired or overlong app sessions never invoke native SDK', () async {
    for (final expiry in [
      DateTime.now().subtract(const Duration(seconds: 1)),
      DateTime.now().add(const Duration(hours: 1)),
    ]) {
      await expectLater(
        sdk().verify(session: session(expiresAt: expiry), consent: true),
        throwsA(isA<VnptFailure>()),
      );
    }
    expect(calls, isEmpty);
  });
  test(
    'a provider or cross-origin route cannot receive app-session auth',
    () async {
      final input = session();
      for (final target in [
        'https://api.idg.vnpt.vn/ai/v1/face/liveness',
        'https://other.example.test/liveness',
        'http://app.example.test/liveness',
      ]) {
        await expectLater(
          sdk().verify(
            session: session(urls: {...input.gatewayUrls, 'liveness': target}),
            consent: true,
          ),
          throwsA(isA<VnptFailure>()),
        );
      }
      expect(calls, isEmpty);
    },
  );
  test(
    'SDK evidence preserves failure JSON and never grants a document status',
    () async {
      handle =
          (_) async => {
            'selfieBytes': image,
            'serviceCallsEnabled': true,
            'compareFaceResult': '{"object":{"result":"NOT_MATCH"}}',
            'livenessFaceResult': '{"object":{"liveness":"failure"}}',
            'clientSession': 'synthetic-session',
          };
      final evidence = await sdk().verify(session: session(), consent: true);
      expect(evidence.compareFaceJson, contains('NOT_MATCH'));
      expect(evidence.livenessFaceJson, contains('failure'));
      expect(calls.single.method, 'verifyPortrait');
      final args = Map<String, dynamic>.from(calls.single.arguments);
      expect(args.keys, isNot(contains('tokenId')));
      expect(args.keys, isNot(contains('tokenKey')));
      expect(args.keys, isNot(contains('accessToken')));
    },
  );
  test(
    'missing liveness or interrupted verification is uncertain and never retried',
    () async {
      handle = (_) async => null;
      await expectLater(
        sdk().verify(session: session(), consent: true),
        throwsA(
          isA<VnptFailure>().having((e) => e.uncertain, 'uncertain', isTrue),
        ),
      );
      expect(calls, hasLength(1));
    },
  );
  test(
    'native failure messages are withheld and a provider attempt is uncertain',
    () async {
      handle =
          (_) async =>
              throw PlatformException(
                code: 'SDK_RESULT_UNCERTAIN',
                message: 'sensitive-native-detail',
              );
      await expectLater(
        sdk().verify(session: session(), consent: true),
        throwsA(
          isA<VnptFailure>()
              .having(
                (e) => e.message,
                'message',
                isNot(contains('sensitive-native-detail')),
              )
              .having((e) => e.uncertain, 'uncertain', isTrue),
        ),
      );
      expect(calls, hasLength(1));
    },
  );
  test('an uncertain SDK session cannot be submitted a second time', () async {
    handle = (_) async => null;
    final input = session();
    await expectLater(
      sdk().verify(session: input, consent: true),
      throwsA(isA<VnptFailure>()),
    );
    await expectLater(
      sdk().verify(session: input, consent: true),
      throwsA(
        isA<VnptFailure>().having((e) => e.uncertain, 'uncertain', isTrue),
      ),
    );
    expect(calls, hasLength(1));
  });
  test('a second invocation cannot open another native activity', () async {
    final pending = Completer<Object?>();
    handle = (_) => pending.future;
    final value = sdk();
    final first = value.capture();
    await Future<void>.delayed(Duration.zero);
    await expectLater(value.capture(), throwsA(isA<VnptFailure>()));
    pending.complete(null);
    expect(await first, isNull);
    expect(calls, hasLength(1));
  });
}
