import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/identity_verification/models/vnpt_ekyc.dart';
import 'package:rentcam/features/identity_verification/presentation/selfie_camera_page.dart';

// Synthetic camera/images only. These tests have no API client or provider.
class TestFrontCamera extends CameraController {
  TestFrontCamera(this.photo)
    : super(
        const CameraDescription(
          name: 'synthetic-front',
          lensDirection: CameraLensDirection.front,
          sensorOrientation: 90,
        ),
        ResolutionPreset.high,
        enableAudio: false,
      );

  final File photo;
  int shots = 0;
  bool released = false;
  DeviceOrientation? lockedOrientation;
  Completer<void>? initialization;
  Completer<void>? shutter;

  @override
  Future<void> initialize() async {
    if (initialization != null) await initialization!.future;
    value = value.copyWith(
      isInitialized: true,
      previewSize: const Size(1280, 720),
    );
  }

  @override
  Future<void> lockCaptureOrientation([DeviceOrientation? orientation]) async {
    lockedOrientation = orientation;
  }

  @override
  Widget buildPreview() => const ColoredBox(color: Colors.indigo);

  @override
  Future<XFile> takePicture() async {
    shots++;
    if (shutter != null) await shutter!.future;
    return XFile(photo.path);
  }

  @override
  Future<void> dispose() async {
    released = true;
    // Avoid native calls: this controller never initialized a platform camera.
    await super.dispose();
  }
}

void main() {
  late Directory directory;
  late File photo;
  late TestFrontCamera camera;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('snaplease-selfie-ui-');
    photo = File('${directory.path}/synthetic.png');
    await photo.writeAsBytes(img.encodePng(img.Image(width: 600, height: 900)));
    camera = TestFrontCamera(photo);
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<GoRouter> open(
    WidgetTester tester, {
    Future<CameraController> Function()? factory,
    ValueChanged<VnptImage?>? onResult,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    final result = await context.push<VnptImage>(
                      SelfieCameraPage.routePath,
                    );
                    onResult?.call(result);
                  },
                  child: const Text('Open capture'),
                ),
              ),
        ),
        GoRoute(
          path: SelfieCameraPage.routePath,
          builder:
              (_, _) => SelfieCameraPage(
                createController: factory ?? () async => camera,
              ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    );
    await tester.tap(find.text('Open capture'));
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> shoot(WidgetTester tester) async {
    final button = find.text('Chụp ảnh khuôn mặt');
    await tester.ensureVisible(button);
    await tester.runAsync(() async {
      await tester.tap(button);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('front preview has an oval, guidance and no fabricated verdict', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(CameraPreview), findsOneWidget);
    expect(find.text('Đặt khuôn mặt trong khung oval'), findsOneWidget);
    expect(
      find.textContaining('Chưa hỗ trợ kiểm tra người thật'),
      findsOneWidget,
    );
    expect(find.text('Dùng ảnh này'), findsNothing);
    expect(camera.lockedOrientation, DeviceOrientation.portraitUp);
    expect(camera.shots, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'capture deletes temporary copy, review and accept return only image',
    (tester) async {
      VnptImage? accepted;
      await open(tester, onResult: (value) => accepted = value);
      await shoot(tester);
      expect(find.text('Kiểm tra ảnh chân dung'), findsOneWidget);
      expect(find.text('Chụp lại'), findsOneWidget);
      expect(find.byType(CameraPreview), findsNothing);
      expect(camera.released, isTrue);
      expect(await tester.runAsync(photo.exists), isFalse);
      expect(accepted, isNull);
      await tester.ensureVisible(find.text('Dùng ảnh này'));
      await tester.tap(find.text('Dùng ảnh này'));
      await tester.pumpAndSettle();
      expect(accepted?.contentType, 'image/png');
      expect(find.text('Open capture'), findsOneWidget);
    },
  );

  testWidgets('retake discards review and reopens front camera', (
    tester,
  ) async {
    final replacement = TestFrontCamera(photo);
    int opens = 0;
    await open(
      tester,
      factory: () async => opens++ == 0 ? camera : replacement,
    );
    await shoot(tester);
    await tester.ensureVisible(find.text('Chụp lại'));
    await tester.pump();
    final retake = find.ancestor(
      of: find.text('Chụp lại'),
      matching: find.byWidgetPredicate((w) => w is TextButton),
    );
    expect(tester.widget<TextButton>(retake).onPressed, isNotNull);
    await tester.runAsync(() async {
      await tester.tap(retake);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    // Reopening briefly shows an indeterminate camera loader. Wait for the
    // initialization/route frame, then assert readiness instead of waiting for
    // every animation (including that loader) to become idle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(opens, 2);
    expect(find.byType(CameraPreview), findsOneWidget);
    expect(find.text('Dùng ảnh này'), findsNothing);
    expect(replacement.shots, 0);
  });

  testWidgets('invalid capture is deleted and never becomes a review', (
    tester,
  ) async {
    await tester.runAsync(() => photo.writeAsBytes([1, 2, 3]));
    await open(tester);
    await shoot(tester);
    expect(find.text('Dùng ảnh này'), findsNothing);
    expect(
      find.text('Chỉ chấp nhận ảnh JPEG hoặc PNG đọc được.'),
      findsOneWidget,
    );
    expect(await tester.runAsync(photo.exists), isFalse);
  });

  testWidgets(
    'permission error can retry without changing verification status',
    (tester) async {
      int opens = 0;
      await open(
        tester,
        factory: () async {
          if (opens++ == 0) {
            throw CameraException('CameraAccessDenied', 'private native error');
          }
          return camera;
        },
      );
      expect(find.textContaining('Cài đặt ứng dụng'), findsOneWidget);
      expect(find.textContaining('private native error'), findsNothing);
      await tester.tap(find.text('Thử lại camera'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraPreview), findsOneWidget);
    },
  );

  testWidgets('background releases camera and resume reopens it', (
    tester,
  ) async {
    final replacement = TestFrontCamera(photo);
    int opens = 0;
    await open(
      tester,
      factory: () async => opens++ == 0 ? camera : replacement,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(camera.released, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(opens, 2);
    expect(find.byType(CameraPreview), findsOneWidget);
  });

  testWidgets('back cancels capture and releases only its own controller', (
    tester,
  ) async {
    bool returned = false;
    VnptImage? accepted;
    await open(
      tester,
      onResult: (value) {
        returned = true;
        accepted = value;
      },
    );
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(returned, isTrue);
    expect(accepted, isNull);
    expect(camera.released, isTrue);
    expect(
      await tester.runAsync(photo.exists),
      isTrue,
    ); // No shutter, so no camera output owned yet.
  });

  testWidgets('small Samsung-sized viewport and large text remain scrollable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    await tester.ensureVisible(find.text('Chụp ảnh khuôn mặt'));
    expect(tester.takeException(), isNull);
  });
}
