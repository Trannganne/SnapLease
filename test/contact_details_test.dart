import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/widgets/app_text_field.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/domain/entities/customer_profile.dart';
import 'package:rentcam/features/account/presentation/bloc/contact_details_cubit.dart';
import 'package:rentcam/features/account/presentation/contact_details_section.dart';
import 'package:rentcam/features/auth/data/auth_repository.dart';
import 'package:rentcam/features/identity_verification/data/identity_verification_repository.dart';

final profile = CustomerProfile.fromJson({
  'hoTen': 'Hồ sơ giữ nguyên',
  'email': 'old@example.invalid',
  'soDienThoai': '0987654321',
  'emailDaXacMinh': true,
  'daXacNhanThongTin': true,
});

Map<String, Object> result({
  String email = 'old@example.invalid',
  String phone = '0912345678',
  bool verified = true,
  bool login = false,
}) => {
  'email': email,
  'soDienThoai': phone,
  'emailDaXacMinh': verified,
  'yeuCauDangNhapLai': login,
};

Dio http(FutureOr<Response<dynamic>> Function(RequestOptions) handle) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) async {
        try {
          final response = await handle(request);
          if ((response.statusCode ?? 500) >= 400) {
            handler.reject(
              DioException(
                requestOptions: request,
                response: response,
                type: DioExceptionType.badResponse,
              ),
            );
          } else {
            handler.resolve(response);
          }
        } on DioException catch (error) {
          handler.reject(error);
        }
      },
    ),
  );
  return dio;
}

ContactDetailsCubit create(AuthRepository repo) {
  final cubit = ContactDetailsCubit(profile, repository: repo);
  addTearDown(cubit.close);
  cubit.startEditing();
  return cubit;
}

Future<void> mount(WidgetTester tester, AuthRepository repo) async {
  final router = GoRouter(
    initialLocation: '/contact',
    routes: [
      GoRoute(
        path: '/contact',
        builder:
            (_, _) => Scaffold(
              body: SingleChildScrollView(
                child: ContactDetailsSection(
                  profile: profile,
                  repository: repo,
                ),
              ),
            ),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('Đăng nhập lại')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
}

Finder field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 'offline-contact'});
    TokenStorage.beforeSessionChange = null;
  });

  test(
    'GET reads the backend email verification flag without deriving it',
    () async {
      final repo = IdentityVerificationRepository(
        dio: http((request) {
          expectSync(request.path, '/api/khach-thue/cua-toi');
          expectSync(request.method, 'GET');
          return Response(
            requestOptions: request,
            statusCode: 200,
            data: {
              'email': 'old@example.invalid',
              'soDienThoai': '0987654321',
              'emailDaXacMinh': true,
            },
          );
        }),
      );
      final saved = await repo.getCustomerProfile(
        sessionToken: 'offline-contact',
      );
      expect(saved.emailDaXacMinh, true);
      expect(CustomerProfile.fromJson({}).emailDaXacMinh, false);
    },
  );

  test(
    'phone-only sends both fields, uses response and preserves session and verification',
    () async {
      var calls = 0, cleanups = 0;
      TokenStorage.beforeSessionChange = () async {
        cleanups++;
      };
      addTearDown(() {
        TokenStorage.beforeSessionChange = null;
      });
      final cubit = create(
        AuthRepository(
          dio: http((request) {
            calls++;
            expectSync(request.path, '/api/auth/lien-he');
            expectSync(request.method, 'PUT');
            expectSync(request.data, {
              'email': 'old@example.invalid',
              'soDienThoai': '0912345678',
            });
            expectSync(
              request.headers['Authorization'],
              'Bearer offline-contact',
            );
            expectSync(request.extra[ApiClient.boundSession], true);
            return Response(
              requestOptions: request,
              statusCode: 200,
              data: result(email: 'OLD@EXAMPLE.INVALID'),
            );
          }),
        ),
      );
      cubit.edit(phone: ' 0912345678 ');
      await cubit.save();
      expect(calls, 1);
      expect(cubit.state.email, 'OLD@EXAMPLE.INVALID');
      expect(cubit.state.phone, '0912345678');
      expect(cubit.state.emailVerified, true);
      expect(cubit.state.editing, false);
      expect(await TokenStorage.getToken(), 'offline-contact');
      expect(cleanups, 0);
      cubit.startEditing();
      await cubit.save();
      expect(calls, 1);
    },
  );

  test(
    'email change applies response before using existing logout and preserves unrelated data',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('device_registration', 'keep');
      await prefs.setString('saved_profile', 'keep');
      var cleanups = 0;
      TokenStorage.beforeSessionChange = () async {
        cleanups++;
      };
      addTearDown(() {
        TokenStorage.beforeSessionChange = null;
      });
      final cubit = create(
        AuthRepository(
          dio: http((request) {
            expectSync(request.data, {
              'email': 'new@example.invalid',
              'soDienThoai': '0987654321',
            });
            return Response(
              requestOptions: request,
              statusCode: 200,
              data: result(
                email: 'NEW@EXAMPLE.INVALID',
                phone: '0987654321',
                verified: false,
                login: true,
              ),
            );
          }),
        ),
      );
      final states = <ContactDetailsState>[];
      final sub = cubit.stream.listen(states.add);
      addTearDown(sub.cancel);
      cubit.edit(email: ' new@example.invalid ');
      await cubit.save();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.email, 'NEW@EXAMPLE.INVALID');
      expect(cubit.state.emailVerified, false);
      expect(cubit.state.loginRequired, true);
      expect(
        states.any(
          (state) => state.successMessage?.contains('đăng nhập lại') == true,
        ),
        true,
      );
      expect(await TokenStorage.getToken(), isNull);
      expect(cleanups, 1);
      expect(prefs.getString('device_registration'), 'keep');
      expect(prefs.getString('saved_profile'), 'keep');
    },
  );

  for (final code in [
    'EMAIL_ALREADY_USED',
    'PHONE_ALREADY_USED',
    'CONTACT_ALREADY_USED',
    'INVALID_CONTACT',
  ]) {
    test('$code maps to the corresponding fields and retains drafts', () async {
      final cubit = create(
        AuthRepository(
          dio: http(
            (request) => Response(
              requestOptions: request,
              statusCode: code == 'INVALID_CONTACT' ? 400 : 409,
              data: {'code': code},
            ),
          ),
        ),
      );
      cubit.edit(email: 'new@example.invalid', phone: '0912345678');
      await cubit.save();
      expect(cubit.state.emailError != null, code != 'PHONE_ALREADY_USED');
      expect(cubit.state.phoneError != null, code != 'EMAIL_ALREADY_USED');
      expect(cubit.state.email, 'new@example.invalid');
      expect(cubit.state.phone, '0912345678');
      expect(cubit.state.saving, false);
      expect(await TokenStorage.getToken(), 'offline-contact');
    });
  }

  test('invalid or unchanged contacts never send an API request', () async {
    var calls = 0;
    final cubit = create(
      AuthRepository(
        dio: http((request) {
          calls++;
          return Response(
            requestOptions: request,
            statusCode: 200,
            data: result(),
          );
        }),
      ),
    );
    await cubit.save();
    cubit.edit(email: ' OLD@EXAMPLE.INVALID ', phone: ' 0987654321 ');
    await cubit.save();
    for (final phone in [
      '12345678',
      '1234567890123456',
      '+84912345678',
      '091 2345678',
      'abc',
    ]) {
      cubit.edit(email: 'not-an-email', phone: phone);
      await cubit.save();
      expect(cubit.state.emailError, isNotNull);
      expect(cubit.state.phoneError, isNotNull);
    }
    expect(calls, 0);
  });

  test(
    'save is single-flight and accepts the backend 9 and 15 digit boundaries',
    () async {
      for (final phone in ['123456789', '123456789012345']) {
        final pending = Completer<Response<dynamic>>();
        var calls = 0;
        late RequestOptions request;
        final cubit = create(
          AuthRepository(
            dio: http((r) {
              calls++;
              request = r;
              return pending.future;
            }),
          ),
        );
        cubit.edit(phone: phone);
        final saving = cubit.save();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await cubit.save();
        expect(cubit.state.saving, true);
        expect(calls, 1);
        pending.complete(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: result(phone: phone),
          ),
        );
        await saving;
        expect(cubit.state.phone, phone);
      }
    },
  );

  test('late email response cannot log out a newer session', () async {
    final pending = Completer<Response<dynamic>>();
    late RequestOptions request;
    final cubit = create(
      AuthRepository(
        dio: http((r) {
          request = r;
          return pending.future;
        }),
      ),
    );
    cubit.edit(email: 'new@example.invalid');
    final saving = cubit.save();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await TokenStorage.saveToken('new-session');
    pending.complete(
      Response(
        requestOptions: request,
        statusCode: 200,
        data: result(login: true),
      ),
    );
    await saving;
    expect(await TokenStorage.getToken(), 'new-session');
  });

  for (final network in [true, false]) {
    testWidgets(
      '${network ? 'network' : 'server'} error keeps typed input and allows manual correction',
      (tester) async {
        var calls = 0;
        final repo = AuthRepository(
          dio: http((request) {
            calls++;
            if (network) {
              throw DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              );
            }
            return Response(requestOptions: request, statusCode: 500);
          }),
        );
        await mount(tester, repo);
        expect(find.text('Email đã xác minh'), findsOneWidget);
        await tester.tap(find.text('Chỉnh sửa'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<AppTextField>(find.byKey(const ValueKey('contact-email')))
              .controller!
              .text,
          profile.email,
        );
        expect(
          tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
          isNull,
        );
        await tester.enterText(field('contact-email'), 'new@example.invalid');
        await tester.enterText(field('contact-phone'), '0912345678');
        await tester.ensureVisible(find.text('Lưu thông tin liên hệ'));
        await tester.tap(find.text('Lưu thông tin liên hệ'));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(
          tester.widget<TextField>(field('contact-email')).controller!.text,
          'new@example.invalid',
        );
        expect(
          tester.widget<TextField>(field('contact-phone')).controller!.text,
          '0912345678',
        );
        expect(
          find.text(
            network
                ? 'Không thể kết nối đến hệ thống. Vui lòng thử lại sau.'
                : 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau ít phút.',
          ),
          findsOneWidget,
        );
        expect(await TokenStorage.getToken(), 'offline-contact');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'successful email update shows notice, clears session and opens login',
    (tester) async {
      final repo = AuthRepository(
        dio: http(
          (request) => Response(
            requestOptions: request,
            statusCode: 200,
            data: result(
              email: 'NEW@EXAMPLE.INVALID',
              verified: false,
              login: true,
            ),
          ),
        ),
      );
      await mount(tester, repo);
      await tester.tap(find.text('Chỉnh sửa'));
      await tester.pumpAndSettle();
      await tester.enterText(field('contact-email'), 'new@example.invalid');
      await tester.pump();
      await tester.ensureVisible(find.text('Lưu thông tin liên hệ'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Lưu thông tin liên hệ'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(await TokenStorage.getToken(), isNull);
      expect(find.text('Đăng nhập lại'), findsOneWidget);
      expect(
        find.text(
          'Cập nhật thông tin liên hệ thành công. Vui lòng đăng nhập lại để xác minh email mới.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
