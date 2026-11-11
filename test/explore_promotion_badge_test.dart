import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/widgets/app_image.dart';
import 'package:rentcam/domain/entities/product.dart';
import 'package:rentcam/features/cart/bloc/cart_bloc.dart';
import 'package:rentcam/features/cart/data/repositories/mock_cart_repository.dart';
import 'package:rentcam/features/catalog/data/catalog_repository.dart';
import 'package:rentcam/features/explore/bloc/explore_bloc.dart';
import 'package:rentcam/features/explore/bloc/explore_event.dart';
import 'package:rentcam/features/explore/bloc/explore_state.dart';
import 'package:rentcam/features/explore/presentation/explore_page.dart';
import 'package:rentcam/features/home/presentation/widgets/product_card.dart';
import 'helpers/home_explore_fakes.dart';

Map<String, dynamic> catalogRow({num percent = 20, num after = 80000}) => {
  'maDongMay': 'DM_TEST',
  'tenDongMay': 'Sony Alpha',
  'anhDaiDien': 'assets/images/camera.png',
  'rating': 4.8,
  'reviewCount': 12,
  'giaThueNgay': 100000,
  'phanTramGiamGia': percent,
  'giaThueNgaySauGiam': after,
  'available': true,
  'tenDanhMuc': 'Máy ảnh',
  'branchIds': <String>[],
};

Future<List<Product>> productsFrom(List<Map<String, dynamic>> rows) async {
  final dio =
      Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              expect(request.method, 'GET');
              expect(request.path, '/api/dong-may');
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {'tongSo': rows.length, 'duLieu': rows},
                ),
              );
            },
          ),
        );
  try {
    final response = await CatalogRepository(dio: dio).getProducts();
    return response['products'] as List<Product>;
  } finally {
    dio.close();
  }
}

Future<List<Product>> productsForWidget(
  WidgetTester tester,
  List<Map<String, dynamic>> rows,
) async => (await tester.runAsync(() => productsFrom(rows)))!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Use SnapLease's font so narrow-card checks measure real text metrics.
    final bytes = await File('assets/fonts/Roboto-Regular.ttf').readAsBytes();
    await (FontLoader('Roboto')
      ..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'maps effective backend promotion without changing the existing price',
    () async {
      final products = await productsFrom([
        catalogRow(),
        catalogRow(percent: 10, after: 90000),
        catalogRow(percent: 12.5, after: 87500),
        catalogRow()
          ..remove('phanTramGiamGia')
          ..remove('giaThueNgaySauGiam'),
        // Future/expired promotions have an effective backend percentage of zero.
        catalogRow(percent: 0, after: 100000)
          ..['phanTramGiamGiaCauHinh'] = 20
          ..['tgBatDau'] = '2999-01-01T00:00:00Z',
        catalogRow(percent: 0, after: 100000)
          ..['phanTramGiamGiaCauHinh'] = 20
          ..['tgKetThuc'] = '2000-01-01T00:00:00Z',
        catalogRow(percent: 0),
        catalogRow(percent: -10),
        catalogRow(after: 100000),
        catalogRow(after: 110000),
        catalogRow()..['giaThueNgaySauGiam'] = null,
        catalogRow()..['phanTramGiamGia'] = '20',
        catalogRow()..['giaThueNgaySauGiam'] = '80000',
      ]);
      expect(products.map((p) => p.hasDiscount), [
        true,
        true,
        true,
        false,
        false,
        false,
        false,
        false,
        false,
        false,
        false,
        false,
        false,
      ]);
      expect(products.map((p) => p.pricePerDay), everyElement('100.000đ/ngày'));
      expect(products.first.discountPercent, 20);
      expect(products.first.originalDailyPrice, 100000);
      expect(products.first.discountedDailyPrice, 80000);
      expect(products[3].discountPercent, isNull);
      expect(products[3].discountedDailyPrice, isNull);
    },
  );

  testWidgets('cards without an effective price reduction never show a badge', (
    tester,
  ) async {
    final products = await productsForWidget(tester, [
      catalogRow(percent: 0),
      catalogRow(after: 100000),
      catalogRow(after: 110000),
      catalogRow()..remove('giaThueNgaySauGiam'),
    ]);
    for (final product in products) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 177,
                height: 350,
                child: ProductCard(product: product, showPromotion: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('product-promotion-badge')),
        findsNothing,
      );
      expect(find.text('Sẵn máy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'badge fits card without overlap or layout changes, dark=$dark scale=$scale',
        (tester) async {
          final product =
              (await productsForWidget(tester, [
                catalogRow(percent: 12.5, after: 87500),
              ])).single;
          Widget card({required bool promotion}) => MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    // Check narrow cards and enlarged text separately; the
                    // existing review row overflows at 142px with 200% text.
                    width: scale == 1 ? 142 : 240,
                    height: 320 * scale,
                    child: ProductCard(
                      product: product,
                      showPromotion: promotion,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpWidget(card(promotion: true));
          await tester.pumpAndSettle();
          expect(find.text('GIẢM 12.5%'), findsOneWidget);
          final badgeFinder = find.byKey(
            const ValueKey('product-promotion-badge'),
          );
          final badge = Rect.fromPoints(
            tester.getTopLeft(badgeFinder),
            tester.getBottomRight(badgeFinder),
          );
          final imageArea = tester.getRect(
            find
                .descendant(
                  of: find.byType(ProductCard),
                  matching: find.byType(Stack),
                )
                .first,
          );
          final availability = tester.getRect(find.text('Sẵn máy'));
          expect(imageArea.contains(badge.topLeft), isTrue);
          expect(imageArea.contains(badge.bottomRight), isTrue);
          expect(badge.overlaps(availability), isFalse);
          expect(
            badge.bottom,
            lessThan(tester.getTopLeft(find.text('Sony Alpha')).dy),
          );
          final cardSize = tester.getSize(find.byType(ProductCard));
          final image = tester.getRect(find.byType(AppImage));
          final price = tester.getRect(find.text('100.000đ'));
          final detail = tester.getRect(find.text('Chi tiết'));
          expect(tester.takeException(), isNull);
          // Other callers keep their existing appearance unless they opt in.
          await tester.pumpWidget(card(promotion: false));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('product-promotion-badge')),
            findsNothing,
          );
          expect(tester.getSize(find.byType(ProductCard)), cardSize);
          expect(tester.getRect(find.byType(AppImage)), image);
          expect(tester.getRect(find.text('100.000đ')), price);
          expect(tester.getRect(find.text('Chi tiết')), detail);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'Explore enables backend badges and both badge and detail taps open the same device',
    (tester) async {
      final products = await productsForWidget(tester, [
        catalogRow(percent: 10, after: 90000),
        catalogRow(percent: 20, after: 80000)..['maDongMay'] = 'DM_OTHER',
      ]);
      final repository =
          ExploreCatalogFake()
            ..reply =
                (_) async => {'tongSo': products.length, 'products': products};
      final bloc = ExploreBloc(repository: repository);
      final cart = CartBloc(repository: MockCartRepository());
      final loaded = bloc.stream.firstWhere(
        (s) => s.status == ExploreStatus.success,
      );
      bloc.add(const ExploreCriteriaChanged());
      await loaded;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const ExplorePage()),
          GoRoute(
            path: '/device/:id',
            builder:
                (_, state) => Scaffold(
                  body: Text('DEVICE ${state.pathParameters['id']}'),
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      addTearDown(cart.close);
      addTearDown(bloc.close);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: bloc),
            BlocProvider.value(value: cart),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GIẢM 10%'), findsOneWidget);
      expect(find.text('GIẢM 20%'), findsOneWidget);
      expect(
        tester
            .widget<ProductCard>(find.byType(ProductCard).first)
            .showPromotion,
        isTrue,
      );
      await tester.ensureVisible(find.text('GIẢM 10%'));
      await tester.tapAt(tester.getCenter(find.text('GIẢM 10%')));
      await tester.pumpAndSettle();
      expect(find.text('DEVICE DM_TEST'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Chi tiết').first);
      await tester.tap(find.text('Chi tiết').first);
      await tester.pumpAndSettle();
      expect(find.text('DEVICE DM_TEST'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
