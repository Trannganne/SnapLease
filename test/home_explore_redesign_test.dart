import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/widgets/user_avatar.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/theme/theme_cubit.dart';
import 'package:rentcam/domain/entities/customer_profile.dart';
import 'package:rentcam/features/account/presentation/bloc/account_cubit.dart';
import 'package:rentcam/features/cart/bloc/cart_bloc.dart';
import 'package:rentcam/features/cart/data/repositories/mock_cart_repository.dart';
import 'package:rentcam/features/home/presentation/home_page.dart';
import 'package:rentcam/features/home/presentation/widgets/home_banner.dart';
import 'package:rentcam/features/home/presentation/widgets/home_quick_actions.dart';
import 'package:rentcam/features/home/presentation/widgets/home_promotions.dart';
import 'package:rentcam/features/home/presentation/widgets/product_card.dart';
import 'package:rentcam/features/home/presentation/widgets/search_filter_bottom_sheet.dart';
import 'package:rentcam/features/explore/bloc/explore_bloc.dart';
import 'package:rentcam/features/explore/bloc/explore_event.dart';
import 'package:rentcam/features/explore/bloc/explore_state.dart';
import 'package:rentcam/features/explore/presentation/explore_page.dart';
import 'package:rentcam/features/main/presentation/main_layout.dart';
import 'package:rentcam/features/branches/presentation/branch_directory_page.dart';
import 'helpers/home_explore_fakes.dart';

class _Profile extends AccountCubit {
  _Profile() {
    show(
      const AccountState(
        username: 'offline-account',
        profile: CustomerProfile(
          hoTen: 'Nguyễn Khách Kiểm Thử',
          soDienThoai: '',
          daXacNhanThongTin: false,
        ),
      ),
    );
  }
  void show(AccountState state) => emit(state);
  @override
  Future<void> load() async {}
}

Future<void> _screen(WidgetTester tester, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _capture(WidgetTester tester, String name) async {
  final context = tester.element(
    find.byKey(const ValueKey('preview-boundary')),
  );
  await tester.runAsync(() async {
    for (final asset in [
      ...HomeBanner.assets,
      'assets/images/logo.png',
      'assets/images/camera.png',
      'assets/images/lens.png',
    ]) {
      await precacheImage(AssetImage(asset), context);
    }
  });
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('preview-boundary')),
  );
  await tester.runAsync(() async {
    final picture = await boundary.toImage(pixelRatio: 1);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    final directory = await Directory(
      'build/home_explore',
    ).create(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}

Widget _app(
  Widget child,
  CartBloc cart, {
  bool dark = false,
  GoRouter? router,
}) {
  final body =
      router == null
          ? MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: child,
          )
          : MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            routerConfig: router,
          );
  return BlocProvider<CartBloc>.value(
    value: cart,
    child: RepaintBoundary(
      key: const ValueKey('preview-boundary'),
      child: body,
    ),
  );
}

// This adapter never opens a socket and rejects every non-GET operation.
class _ReadOnlyApi implements HttpClientAdapter {
  final methods = <String>[];
  String username = 'offline-user';
  int meReads = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    methods.add(options.method);
    expect(options.method, 'GET');
    if (options.path == '/api/auth/me') meReads++;
    final Object body = switch (options.path) {
      '/api/auth/me' => {
        'maTaiKhoan': 'OFFLINE_ACCOUNT',
        'maKhachThue': 'OFFLINE_CUSTOMER',
        'tenDangNhap': username,
        'vaiTro': 'KHACH_HANG',
      },
      '/api/khach-thue/cua-toi' => {
        'hoTen': 'Khách Kiểm Thử',
        'soDienThoai': '',
        'daXacNhanThongTin': false,
      },
      '/api/danh-muc' => [
        {'maDanhMuc': 'DM001', 'tenDanhMuc': 'Máy ảnh', 'moTa': ''},
        {'maDanhMuc': 'DM002', 'tenDanhMuc': 'Ống kính', 'moTa': ''},
      ],
      '/api/thuong-hieu' => [
        {'maThuongHieu': 'BRAND', 'tenThuongHieu': 'Thương hiệu mẫu'},
      ],
      '/api/cua-hang' => [
        {
          'maCuaHang': 'BRANCH',
          'tenCuaHang': 'Chi nhánh mẫu',
          'diaChi': 'Địa chỉ mẫu',
        },
      ],
      '/api/dong-may' => {
        'tongSo': 2,
        'duLieu': [
          for (var i = 0; i < 2; i++)
            {
              'maDongMay': 'MODEL_$i',
              'tenDongMay':
                  i == 0
                      ? 'Máy ảnh mirrorless chuyên nghiệp'
                      : 'Ống kính dành cho hành trình sáng tạo',
              'anhDaiDien':
                  i == 0
                      ? 'assets/images/camera.png'
                      : 'assets/images/lens.png',
              'giaThueNgay': 450000,
              'rating': 4.8,
              'reviewCount': 23,
              'available': true,
              'tenDanhMuc': 'Máy ảnh',
              'branchIds': ['BRANCH'],
            },
        ],
      },
      '/api/thong-bao' => {
        'trang': 1,
        'kichThuocTrang': 20,
        'tongSo': 0,
        'duLieu': [],
      },
      _ when options.path.contains('chua-doc') => {'tongSo': 0},
      _ => <Object>[],
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final flutter = Platform.environment['FLUTTER_ROOT'];
    if (flutter != null) {
      final font = File(
        '$flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      if (await font.exists()) {
        await (FontLoader('Roboto')..addFont(
          font.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        )).load();
      }
      final icons = File(
        '$flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      );
      if (await icons.exists()) {
        await (FontLoader('MaterialIcons')
          ..addFont(icons.readAsBytes().then(ByteData.sublistView))).load();
      }
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'header uses profile name, username fallback and a friendly empty fallback',
    (tester) async {
      final cart = CartBloc(repository: MockCartRepository());
      addTearDown(cart.close);
      final account = _Profile();
      addTearDown(account.close);
      await tester.pumpWidget(_app(HomePage(account: account), cart));
      await tester.pumpAndSettle();
      expect(find.text('Nguyễn Khách Kiểm Thử'), findsOneWidget);
      expect(find.text('Tuan'), findsNothing);
      account.show(const AccountState(username: 'actual-login-name'));
      await tester.pumpAndSettle();
      expect(find.text('actual-login-name'), findsOneWidget);
      account.show(const AccountState());
      await tester.pumpAndSettle();
      expect(find.text('Chào mừng bạn'), findsOneWidget);
      expect(find.byType(ProductCard), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final (width, scale, dark) in [
    (320.0, 2.0, false),
    (390.0, 1.0, false),
    (700.0, 1.0, false),
    (390.0, 2.0, true),
  ]) {
    testWidgets('Home promotions fit $width dp, scale=$scale, dark=$dark', (
      tester,
    ) async {
      await _screen(tester, width);
      final cart = CartBloc(repository: MockCartRepository());
      addTearDown(cart.close);
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: HomePromotions(),
              ),
            ),
          ),
          cart,
          dark: dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10%'), findsNWidgets(2));
      expect(find.text('20%'), findsNothing);
      expect(find.text('Ưu đãi khách hàng mới'), findsOneWidget);
      expect(find.text('Thuê nhiều, tiết kiệm hơn'), findsOneWidget);
      expect(
        find.text(
          'Ưu đãi không cộng dồn. Mức giảm tối đa theo hai chương trình này là 10%.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      if (width == 390 && scale == 1) {
        await _capture(tester, 'home_promotions_390');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [360.0, 393.0, 412.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Home fits $width dp, dark=$dark, and shortcuts form a 3-2 grid',
        (tester) async {
          await _screen(tester, width);
          final cart = CartBloc(repository: MockCartRepository());
          addTearDown(cart.close);
          await tester.pumpWidget(
            _app(
              const HomeView(
                displayName: 'Người dùng có tên dài để kiểm tra bố cục',
              ),
              cart,
              dark: dark,
            ),
          );
          await tester.pumpAndSettle();
          final keys = [
            'settlement',
            'renewal',
            'renewalHistory',
            'branches',
            'handoverHistory',
          ];
          await tester.ensureVisible(find.byType(HomeQuickActions));
          await tester.pumpAndSettle();
          final points =
              keys
                  .map(
                    (key) => tester.getTopLeft(
                      find.byKey(ValueKey('shortcut-$key')),
                    ),
                  )
                  .toList();
          expect(points[0].dy, points[1].dy);
          expect(points[1].dy, points[2].dy);
          expect(points[3].dy, points[4].dy);
          expect(points[3].dy, greaterThan(points[0].dy));
          expect(tester.takeException(), isNull);
          if (width == 393 && !dark) await _capture(tester, 'home_393');
          if (width == 393 && dark) await _capture(tester, 'home_dark_393');
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets(
    'carousel advances after three seconds, swipes reset delay, and lifecycle/tab pause stops it',
    (tester) async {
      Widget banner(bool active) => MaterialApp(
        home: TickerMode(
          enabled: active,
          child: const Scaffold(body: HomeBanner()),
        ),
      );
      int current() =>
          tester
              .widget<PageView>(find.byType(PageView))
              .controller!
              .page!
              .round();
      await tester.pumpWidget(banner(true));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(current(), 0);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(current(), 1);
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(current(), 2);
      await tester.pump(const Duration(seconds: 2));
      expect(current(), 2);
      await tester.pumpWidget(banner(false));
      await tester.pump(const Duration(seconds: 10));
      expect(current(), 2);
      await tester.pumpWidget(banner(true));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      expect(current(), 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(current(), 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      expect(tester.takeException(), isNull);
    },
  );

  for (final action in [
    'settlement',
    'renewal',
    'renewalHistory',
    'branches',
    'handoverHistory',
  ]) {
    testWidgets('shortcut $action opens its own route', (tester) async {
      final cart = CartBloc(repository: MockCartRepository());
      addTearDown(cart.close);
      final path =
          action == 'branches' ? '/branches' : '/rental-activity/$action';
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomeView()),
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text('destination:$action')),
          ),
        ],
      );
      await tester.pumpWidget(_app(const SizedBox(), cart, router: router));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(ValueKey('shortcut-$action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('shortcut-$action')));
      await tester.pumpAndSettle();
      expect(find.text('destination:$action'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }

  for (final width in [360.0, 393.0, 412.0]) {
    testWidgets(
      'Explore fits $width dp, categories scroll, and server-filtered results open details',
      (tester) async {
        await _screen(tester, width);
        final repo = ExploreCatalogFake();
        final bloc = ExploreBloc(repository: repo);
        final cart = CartBloc(repository: MockCartRepository());
        addTearDown(cart.close);
        addTearDown(bloc.close);
        final done = bloc.stream.firstWhere(
          (s) => s.status == ExploreStatus.success,
        );
        bloc.add(const ExploreCriteriaChanged());
        await done;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder:
                  (_, _) => BlocProvider.value(
                    value: bloc,
                    child: const ExplorePage(),
                  ),
            ),
            GoRoute(
              path: '/device/:id',
              builder:
                  (_, state) => Text('device:${state.pathParameters['id']}'),
            ),
          ],
        );
        await tester.pumpWidget(_app(const SizedBox(), cart, router: router));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('category-CATEGORY_1')));
        await tester.pumpAndSettle();
        expect(repo.requests.last.category, 'CATEGORY_1');
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('category-CATEGORY_1')),
              )
              .selected,
          isTrue,
        );
        final scroll = find.byKey(const ValueKey('explore-categories'));
        await tester.drag(scroll, const Offset(-650, 0));
        await tester.pumpAndSettle();
        expect(
          tester
              .getRect(find.byKey(const ValueKey('category-CATEGORY_5')))
              .right,
          lessThanOrEqualTo(width + 12),
        );
        await tester.enterText(
          find.byKey(const ValueKey('explore-search')),
          'lens',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(repo.requests.last.keyword, 'lens');
        expect(repo.requests.last.category, 'CATEGORY_1');
        final card = find.byType(ProductCard).first;
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (width == 393) await _capture(tester, 'explore_393');
        await tester.tap(
          find.descendant(of: card, matching: find.text('Chi tiết')),
        );
        await tester.pumpAndSettle();
        expect(find.text('device:CATEGORY_1_A'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        router.dispose();
      },
    );
  }

  testWidgets(
    'product images use half of a stable card and enlarged text fits',
    (tester) async {
      await _screen(tester, 360);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 162,
                  height: 460,
                  child: ProductCard(
                    product: sampleProduct(),
                    branchLabel: 'Chi nhánh có tên rất dài',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final photo = find.byType(Image).first;
      expect(
        tester.getSize(photo).height /
            tester.getSize(find.byType(ProductCard)).height,
        closeTo(.45, .05),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'branch directory displays the real repository addresses without a native map or write',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BranchDirectoryPage(repository: ExploreCatalogFake()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chi nhánh kiểm thử'), findsOneWidget);
      expect(find.text('Địa chỉ mẫu'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Explore keeps search usable with a keyboard at 360dp', (
    tester,
  ) async {
    await _screen(tester, 360);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    final bloc = ExploreBloc(repository: ExploreCatalogFake());
    final cart = CartBloc(repository: MockCartRepository());
    addTearDown(bloc.close);
    addTearDown(cart.close);
    final done = bloc.stream.firstWhere(
      (s) => s.status == ExploreStatus.success,
    );
    bloc.add(const ExploreCriteriaChanged());
    await done;
    await tester.pumpWidget(
      _app(BlocProvider.value(value: bloc, child: const ExplorePage()), cart),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('explore-search')),
      'camera',
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const ValueKey('explore-search'))).bottom,
      lessThan(360),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'filter sheet preserves keyword and brand and applies branch only on confirmation',
    (tester) async {
      await _screen(tester, 360);
      final repo = ExploreCatalogFake();
      final bloc = ExploreBloc(repository: repo);
      final cart = CartBloc(repository: MockCartRepository());
      addTearDown(bloc.close);
      addTearDown(cart.close);
      final done = bloc.stream.firstWhere(
        (s) => s.status == ExploreStatus.success,
      );
      bloc.add(
        const ExploreCriteriaChanged(
          keyword: 'lens',
          brandId: 'OFFLINE_BRAND',
          categoryId: 'CATEGORY_1',
        ),
      );
      await done;
      await tester.pumpWidget(
        _app(BlocProvider.value(value: bloc, child: const ExplorePage()), cart),
      );
      await tester.pumpAndSettle();
      final count = repo.requests.length;
      await tester.tap(find.byKey(const ValueKey('explore-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SearchFilterBottomSheet),
          matching: find.text('Chi nhánh kiểm thử'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.requests.length, count);
      await tester.tap(find.text('Áp dụng bộ lọc →'));
      await tester.pumpAndSettle();
      expect(repo.requests.last.keyword, 'lens');
      expect(repo.requests.last.brand, 'OFFLINE_BRAND');
      expect(repo.requests.last.category, 'CATEGORY_1');
      expect(repo.requests.last.branch, 'OFFLINE_BRANCH');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'three tabs share username avatar without duplicate reads across logout, login and remount',
    (tester) async {
      await _screen(tester, 393);
      SharedPreferences.setMockInitialValues({
        'access_token': 'offline-session-A',
      });
      final dio = ApiClient.instance;
      final original = dio.httpClientAdapter;
      final adapter = _ReadOnlyApi()..username = 'khaine';
      dio.httpClientAdapter = adapter;
      addTearDown(() => dio.httpClientAdapter = original);
      final cart = CartBloc(repository: MockCartRepository());
      final theme = ThemeCubit();
      addTearDown(cart.close);
      addTearDown(theme.close);
      Widget app() => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cart),
          BlocProvider.value(value: theme),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const MainLayout(),
        ),
      );
      Future<void> checkAvatars(String letter) async {
        for (final label in ['Tài khoản', 'Hợp đồng', 'Thông báo']) {
          await tester.tap(
            find.descendant(
              of: find.byType(BottomNavigationBar),
              matching: find.text(label),
            ),
          );
          await tester.pumpAndSettle();
          final avatar = find.byType(UserAvatar);
          expect(avatar, findsOneWidget, reason: label);
          expect(
            tester.widget<UserAvatar>(avatar).displayName,
            letter,
            reason: label,
          );
          expect(
            find.descendant(of: avatar, matching: find.text(letter)),
            findsOneWidget,
          );
        }
      }

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await checkAvatars('K');
      expect(adapter.meReads, 1);

      await tester.runAsync(TokenStorage.deleteToken);
      await tester.pumpAndSettle();
      expect(find.text('K', skipOffstage: false), findsNothing);
      expect(
        tester.widget<UserAvatar>(find.byType(UserAvatar)).displayName,
        '?',
      );
      expect(adapter.meReads, 1);

      adapter.username = 'minh';
      await tester.runAsync(() => TokenStorage.saveToken('offline-session-B'));
      await tester.pumpAndSettle();
      await checkAvatars('M');
      expect(adapter.meReads, 2);

      // Recreate the UI/account state while retaining the saved session.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await checkAvatars('M');
      expect(adapter.meReads, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'real MainLayout retains five tabs and transitions Home/Explore/Notifications without writes',
    (tester) async {
      await _screen(tester, 393);
      SharedPreferences.setMockInitialValues({
        'access_token': 'offline-only-session',
        'session_account_id': 'OFFLINE_ACCOUNT',
      });
      final dio = ApiClient.instance;
      final original = dio.httpClientAdapter;
      final adapter = _ReadOnlyApi();
      dio.httpClientAdapter = adapter;
      addTearDown(() => dio.httpClientAdapter = original);
      final cart = CartBloc(repository: MockCartRepository());
      final theme = ThemeCubit();
      addTearDown(cart.close);
      addTearDown(theme.close);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: cart),
            BlocProvider.value(value: theme),
          ],
          child: RepaintBoundary(
            key: const ValueKey('preview-boundary'),
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const MainLayout(),
              debugShowCheckedModeBanner: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bar = find.byType(BottomNavigationBar);
      expect(
        tester.widget<BottomNavigationBar>(bar).items.map((e) => e.label),
        ['Trang chủ', 'Khám phá', 'Hợp đồng', 'Thông báo', 'Tài khoản'],
      );
      await _capture(tester, 'home_with_navigation_393');
      await tester.tap(
        find.descendant(of: bar, matching: find.text('Khám phá')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<BottomNavigationBar>(bar).currentIndex, 1);
      await _capture(tester, 'explore_with_navigation_393');
      await tester.enterText(
        find.byKey(const ValueKey('explore-search')),
        'saved draft',
      );
      await tester.tap(
        find.descendant(of: bar, matching: find.text('Trang chủ')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thông báo').first);
      await tester.pumpAndSettle();
      expect(tester.widget<BottomNavigationBar>(bar).currentIndex, 3);
      await tester.tap(
        find.descendant(of: bar, matching: find.text('Khám phá')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('explore-search')))
            .controller!
            .text,
        'saved draft',
      );
      expect(adapter.methods.every((m) => m == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
