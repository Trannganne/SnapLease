import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/theme/theme_cubit.dart';
import 'package:rentcam/features/account/presentation/account_page.dart';
import 'package:rentcam/features/account/presentation/bloc/account_cubit.dart';
import 'package:rentcam/features/account/presentation/support_center_page.dart';
import 'package:rentcam/features/cart/bloc/cart_bloc.dart';
import 'package:rentcam/features/cart/data/repositories/mock_cart_repository.dart';

class _AccountFixture extends AccountCubit {
  @override
  Future<void> load() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final calls = <MethodCall>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          expect(call.method, 'launch');
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> mount(
    WidgetTester tester, {
    ThemeData? theme,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
        home: const SupportCenterPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  }

  Future<void> tapAction(WidgetTester tester, String label) async {
    final button = find.widgetWithText(ElevatedButton, label);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('hotline opens the exact tel URI in an external app', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('1900 123 123'), findsOneWidget);
    await tapAction(tester, 'Gọi ngay');
    expect(calls, hasLength(1));
    expect(calls.single.arguments['url'], 'tel:1900123123');
    expect(calls.single.arguments['useSafariVC'], isFalse);
    expect(calls.single.arguments['useWebView'], isFalse);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('email opens a composer with the exact recipient and subject', (
    tester,
  ) async {
    await mount(tester);
    await tapAction(tester, 'Soạn email');
    expect(calls, hasLength(1));
    final uri = Uri.parse(calls.single.arguments['url'] as String);
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'snaplease.notifications@gmail.com');
    expect(uri.queryParameters, {'subject': 'Yêu cầu hỗ trợ - SnapLease'});
    expect(uri.query, isNot(contains('+')));
    expect(calls.single.arguments['useSafariVC'], isFalse);
    expect(calls.single.arguments['useWebView'], isFalse);
    expect(find.byType(SnackBar), findsNothing);
  });

  for (final label in ['Gọi ngay', 'Soạn email']) {
    for (final throwsError in [false, true]) {
      testWidgets('$label shows helpful feedback when launch '
          '${throwsError ? 'throws' : 'returns false'}', (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              if (throwsError) {
                throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
              }
              return false;
            });
        await mount(tester);
        await tapAction(tester, label);
        expect(calls, hasLength(1));
        final message = find.descendant(
          of: find.byType(SnackBar),
          matching: find.byType(Text),
        );
        expect(message, findsOneWidget);
        expect(
          tester.widget<Text>(message).data,
          contains(
            label == 'Gọi ngay'
                ? '1900123123'
                : 'snaplease.notifications@gmail.com',
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '320px layout, dark=$dark, text scale=$scale stays readable',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await mount(
            tester,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            textScale: scale,
          );
          for (final contact in [
            '1900 123 123',
            'snaplease.notifications@gmail.com',
          ]) {
            final text = find.text(contact);
            await tester.scrollUntilVisible(text, 160);
            await tester.pumpAndSettle();
            final paragraph = tester.renderObject<RenderParagraph>(text);
            expect(paragraph.didExceedMaxLines, isFalse);
            expect(paragraph.maxLines, isNull);
            expect(paragraph.overflow, isNot(TextOverflow.ellipsis));
            expect(tester.takeException(), isNull);
          }
          for (final title in [
            'Đặt thuê và thanh toán',
            'Sự cố trong quá trình sử dụng thiết bị',
            'Nhận và trả thiết bị',
            'Hợp đồng, tiền cọc và quyết toán',
          ]) {
            await tester.scrollUntilVisible(find.text(title), 160);
            await tester.pumpAndSettle();
            expect(find.text(title), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
          await tester.scrollUntilVisible(
            find.textContaining('Vui lòng mô tả rõ'),
            160,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(calls, isEmpty);
        },
      );
    }
  }

  testWidgets('account support item opens the production route and returns', (
    tester,
  ) async {
    final account = _AccountFixture();
    final cart = CartBloc(repository: MockCartRepository());
    final theme = ThemeCubit();
    addTearDown(account.close);
    addTearDown(cart.close);
    addTearDown(theme.close);
    final production = AppRouter.createRouter();
    addTearDown(production.dispose);
    final supportRoute = production.configuration.routes
        .whereType<GoRoute>()
        .singleWhere((route) => route.path == AppRouter.supportCenter);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => AccountPage(account: account)),
        supportRoute,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<CartBloc>.value(value: cart),
          BlocProvider<ThemeCubit>.value(value: theme),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.text('Hỗ trợ kỹ thuật 24/7');
    await tester.scrollUntilVisible(menu, 300);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.byType(SupportCenterPage), findsOneWidget);
    expect(router.canPop(), isTrue);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(SupportCenterPage), findsNothing);
    expect(router.canPop(), isFalse);
    expect(menu, findsOneWidget);
    expect(find.text('Trợ lý SNAPLEASE'), findsOneWidget);
    expect(find.text('Câu hỏi thường gặp (FAQ)'), findsOneWidget);
    expect(calls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
