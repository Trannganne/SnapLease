import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/identity_verification/bloc/identity_verification_bloc.dart';
import 'package:rentcam/features/identity_verification/bloc/identity_verification_event.dart';
import 'package:rentcam/features/identity_verification/bloc/identity_verification_state.dart';
import 'package:rentcam/features/identity_verification/presentation/identity_verification_page.dart';
import 'package:rentcam/features/rental/bloc/rental_bloc.dart';

import 'account_identity_test.dart' as fixtures;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory photos;
  late File front;
  late File back;
  late List<int> frontBytes;
  late List<int> backBytes;

  setUpAll(() async {
    // Synthetic images only; intentionally below VNPT's portrait dimensions.
    photos = await Directory.systemTemp.createTemp('snaplease-ocr-review-');
    frontBytes = img.encodePng(img.Image(width: 80, height: 50));
    backBytes = img.encodePng(img.Image(width: 96, height: 60));
    front = await File('${photos.path}/front.png').writeAsBytes(frontBytes);
    back = await File('${photos.path}/back.png').writeAsBytes(backBytes);
  });
  tearDownAll(() async {
    await front.delete();
    await back.delete();
    await photos.delete();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 'offline-A'});
  });

  Future<void> extract(IdentityVerificationBloc identity) async {
    identity
      ..add(SetFrontImage(front.path))
      ..add(SetBackImage(back.path))
      ..add(const ToggleConsent(true));
    await fixtures.tick();
    identity.add(SubmitVerification());
    await fixtures.tick();
  }

  Future<void> mount(
    WidgetTester tester,
    IdentityVerificationBloc identity,
    RentalBloc rental, {
    bool fromAccount = true,
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Account destination')),
        ),
        GoRoute(
          path: '/identity',
          builder: (_, _) => IdentityVerificationView(fromAccount: fromAccount),
        ),
        GoRoute(
          path: '/rental-confirmation',
          builder: (_, _) => const Scaffold(body: Text('Rental destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: identity),
          BlocProvider<RentalBloc>.value(value: rental),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
        ),
      ),
    );
    router.push('/identity');
    await tester.pumpAndSettle();
  }

  for (final layout in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets('review shows all data and both actual images at $layout', (
      tester,
    ) async {
      final repo = fixtures.IdentityRepo();
      final identity = IdentityVerificationBloc(
        scanner: fixtures.Scanner(),
        repository: repo,
      );
      final rental = fixtures.Rental(repo);
      addTearDown(identity.close);
      addTearDown(rental.close);
      await tester.runAsync(() => extract(identity));
      await mount(
        tester,
        identity,
        rental,
        width: layout.$1,
        textScale: layout.$2,
      );
      expect(find.text('Trích xuất thành công'), findsOneWidget);
      for (final value in [
        'OFFLINE_ID',
        'Offline name',
        '1990-01-01',
        'NAM',
        'VN',
        'Offline address',
        '2020-01-01',
        'Offline issuer',
      ]) {
        expect(find.text(value), findsOneWidget);
      }
      expect(find.text('Mặt trước CCCD'), findsOneWidget);
      expect(find.text('Mặt sau CCCD'), findsOneWidget);
      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(images, hasLength(2));
      expect((images[0].image as FileImage).file.path, front.path);
      expect((images[1].image as FileImage).file.path, back.path);
      final frontRect = tester.getRect(find.byType(Image).first);
      final backRect = tester.getRect(find.byType(Image).last);
      expect(frontRect.top, backRect.top);
      expect(frontRect.right, lessThan(backRect.left));
      expect(find.text('Trích xuất thông tin'), findsNothing);
      expect(find.textContaining('Xác minh thành công'), findsNothing);
      expect(find.text('Chụp chân dung'), findsNothing);
      expect(find.textContaining('quét chip'), findsNothing);
      expect(
        find.textContaining('Thông tin được trích xuất tự động bằng OCR/QR.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      if (layout.$2 == 1) {
        await tester.ensureVisible(find.byType(Image).first);
        await tester.tap(find.byType(Image).first);
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.tap(find.byTooltip('Đóng'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Chụp lại CCCD'));
      await tester.tap(find.text('Chụp lại CCCD'));
      await tester.pumpAndSettle();
      expect(identity.state.frontImage, isNull);
      expect(identity.state.backImage, isNull);
      expect(identity.state.extractedData, isNull);
      expect(find.text('Đọc thông tin CCCD'), findsOneWidget);
      expect(repo.uploads, 0);
      expect(repo.confirmations, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'confirmation failure stays on review and retries without re-upload',
    (tester) async {
      final repo = fixtures.IdentityRepo()..failConfirmation = true;
      final identity = IdentityVerificationBloc(
        scanner: fixtures.Scanner(),
        repository: repo,
      );
      final rental = fixtures.Rental(repo);
      addTearDown(identity.close);
      addTearDown(rental.close);
      await tester.runAsync(() => extract(identity));
      await mount(tester, identity, rental);
      final confirm = find.text('Xác nhận và tiếp tục');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(identity.state.status, IdentityVerificationStatus.confirmError);
      expect(find.text('Trích xuất thành công'), findsOneWidget);
      expect(find.text('Trích xuất thông tin'), findsNothing);
      expect(find.byType(Image), findsNWidgets(2));
      repo.failConfirmation = false;
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Account destination'), findsOneWidget);
      expect(repo.uploads, 1);
      expect(repo.confirmations, 2);
      expect(identity.state.savedDocumentStatus, 'CHO_XAC_MINH');
    },
  );

  for (final fromAccount in [true, false]) {
    testWidgets(
      'OCR confirmation uses only document APIs; account=$fromAccount',
      (tester) async {
        final requests = <RequestOptions>[];
        var saved = false;
        final interceptor = InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            Object? data;
            var status = 200;
            switch ((request.method, request.path)) {
              case ('POST', '/api/giay-to'):
                data = {'maGiayTo': 'OFFLINE_DOC'};
                status = 201;
              case ('POST', '/api/khach-thue/xac-nhan-danh-tinh'):
                saved = true;
                data = {'success': true};
              case ('GET', '/api/khach-thue/cua-toi'):
                data = {
                  ...fixtures.profile(),
                  'cccd': 'OFFLINE_ID',
                  'daXacNhanThongTin': saved,
                };
              case ('GET', '/api/giay-to/cua-toi'):
                data =
                    saved
                        ? [
                          {
                            'maGiayTo': 'OFFLINE_DOC',
                            'loaiGiayTo': 'CCCD',
                            'soGiayTo': 'OFFLINE_ID',
                            'trangThaiXacMinh': 'CHO_XAC_MINH',
                            'matTruocUrl': '/api/giay-to/anh/offline-front.png',
                            'matSauUrl': '/api/giay-to/anh/offline-back.png',
                          },
                        ]
                        : [];
              default:
                handler.reject(DioException(requestOptions: request));
                return;
            }
            handler.resolve(
              Response(requestOptions: request, statusCode: status, data: data),
            );
          },
        );
        ApiClient.instance.interceptors.add(interceptor);
        addTearDown(() => ApiClient.instance.interceptors.remove(interceptor));
        // Exercise the default OCR repository, including with the legacy VNPT flag on.
        final identity = IdentityVerificationBloc(scanner: fixtures.Scanner());
        final rental = fixtures.Rental(fixtures.IdentityRepo());
        rental.show(
          RentalState(
            maGiuCho: 'OFFLINE_HOLD',
            branchId: 'OFFLINE_BRANCH',
            reservedBranchId: 'OFFLINE_BRANCH',
            pickupDate: DateTime(2030, 1, 1),
            reservedPickupDate: DateTime(2030, 1, 1),
            returnDate: DateTime(2030, 1, 2),
            reservedReturnDate: DateTime(2030, 1, 2),
            quantity: 2,
            reservedQuantity: 2,
            initialTimeRemaining: const Duration(minutes: 10),
          ),
        );
        addTearDown(identity.close);
        addTearDown(rental.close);
        await tester.runAsync(() => extract(identity));
        await mount(tester, identity, rental, fromAccount: fromAccount);
        await tester.ensureVisible(find.text('Xác nhận và tiếp tục'));
        await tester.tap(find.text('Xác nhận và tiếp tục'));
        for (var i = 0; i < 30; i++) {
          await tester.runAsync(fixtures.tick);
          await tester.pump(const Duration(milliseconds: 50));
          if (find
              .text(
                fromAccount
                    ? 'Account destination'
                    : 'Giấy tờ đang chờ xác minh',
              )
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        await tester.pumpAndSettle();
        expect(
          find.text(
            fromAccount ? 'Account destination' : 'Giấy tờ đang chờ xác minh',
          ),
          findsOneWidget,
        );
        if (!fromAccount) {
          expect(find.text('Rental destination'), findsNothing);
          await tester.tap(find.text('Đã hiểu'));
          await tester.pumpAndSettle();
        }
        final posts = requests.where((r) => r.method == 'POST').toList();
        expect(posts.map((r) => r.path), [
          '/api/giay-to',
          '/api/khach-thue/xac-nhan-danh-tinh',
        ]);
        expect(
          posts[0].data['MatTruocUrl'],
          'data:image/jpeg;base64,${base64Encode(frontBytes)}',
        );
        expect(
          posts[0].data['MatSauUrl'],
          'data:image/jpeg;base64,${base64Encode(backBytes)}',
        );
        expect(posts[1].data, {
          'MaGiayTo': 'OFFLINE_DOC',
          'Cccd': 'OFFLINE_ID',
          'HoTen': 'Offline name',
          'NgaySinh': '1990-01-01',
          'GioiTinh': 'NAM',
          'QuocTich': 'VN',
          'DiaChiThuongTru': 'Offline address',
          'NgayCap': '2020-01-01',
          'NoiCap': 'Offline issuer',
        });
        expect(requests.any((r) => r.path.contains('vnpt')), isFalse);
        expect(identity.state.savedDocumentStatus, 'CHO_XAC_MINH');
        expect(rental.state.maGiuCho, 'OFFLINE_HOLD');
        expect(rental.state.quantity, 2);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
