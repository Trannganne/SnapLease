import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/widgets/app_text_field.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/core/widgets/snap_loading_view.dart';
import 'package:rentcam/features/auth/change_password/bloc/change_password_cubit.dart';
import 'package:rentcam/features/auth/change_password/presentation/change_password_page.dart';
import 'package:rentcam/features/auth/data/auth_repository.dart';
import 'package:rentcam/features/contract/data/contract_list_repository.dart';
import 'package:rentcam/features/contract/domain/models/contract_summary_model.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_bloc.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_event.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_state.dart';
import 'package:rentcam/features/contract/presentation/list/contract_list_page.dart';
import 'package:rentcam/features/contract/presentation/journal/rental_journal_page.dart';
import 'package:rentcam/features/contract/presentation/journal/rental_journal_view_data.dart';

Dio _http(
  int status, {
  Object? data,
  bool timeout = false,
  void Function(RequestOptions)? inspect,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        inspect?.call(request);
        final response = Response(
          requestOptions: request,
          statusCode: status,
          data: data,
        );
        if (status >= 400 || timeout) {
          handler.reject(
            DioException(
              requestOptions: request,
              response: timeout ? null : response,
              type:
                  timeout
                      ? DioExceptionType.receiveTimeout
                      : DioExceptionType.badResponse,
            ),
          );
        } else {
          handler.resolve(response);
        }
      },
    ),
  );
  return dio;
}

class _PasswordRepository extends AuthRepository {
  int calls = 0;
  final response = Completer<void>();
  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    calls++;
    return response.future;
  }
}

class _JournalRepository extends ContractListRepository {
  int reads = 0;
  RentalJournal snapshot = const RentalJournal(
    bookedCount: 9,
    cancelledCount: 2,
    totalPaid: 7654321,
  );
  Completer<RentalJournal>? pending;
  bool fail = false;
  @override
  Future<RentalJournal> getJournal() async {
    reads++;
    if (fail) throw Exception('Không thể kết nối đến máy chủ.');
    return pending == null ? snapshot : await pending!.future;
  }
}

Map<String, dynamic> _row(String status) => {
  'maHopDong': 'HD-$status',
  'trangThai': status,
  'ngayTaoHopDong': '2026-11-07T01:30:00Z',
  'ngayKy': null,
  'thoiGianBanGiao': null,
  'thoiGianTraDuKien': null,
  'thietBi': null,
  'tenCuaHang': null,
  'soLuongThietBi': 3,
  'tongTien': 1000000,
  'tongTienCoc': 500000,
  'soTienDaThanhToan': 125000,
};

Future<void> _load(ContractListBloc bloc) async {
  final loaded = bloc.stream.firstWhere(
    (state) =>
        state.status == ContractListStatus.loaded ||
        state.status == ContractListStatus.error,
  );
  bloc.add(LoadContracts());
  await loaded;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'access_token': 'offline-session',
      'session_account_id': 'offline-account',
    });
  });

  test(
    'change password uses PUT body and captured bearer; accepts only 204',
    () async {
      final repository = AuthRepository(
        dio: _http(
          204,
          inspect: (request) {
            expect(request.method, 'PUT');
            expect(request.path, '/api/auth/doi-mat-khau');
            expect(request.queryParameters, isEmpty);
            expect(request.headers['Authorization'], 'Bearer offline-session');
            expect(request.data, {
              'matKhauCu': 'OldPassword@123',
              'matKhauMoi': 'NewPassword@123',
            });
          },
        ),
      );
      await repository.changePassword(
        currentPassword: 'OldPassword@123',
        newPassword: 'NewPassword@123',
      );
      await expectLater(
        AuthRepository(dio: _http(200)).changePassword(
          currentPassword: 'OldPassword@123',
          newPassword: 'NewPassword@123',
        ),
        throwsA(isA<ChangePasswordFailure>()),
      );
      expect(await TokenStorage.getToken(), 'offline-session');
    },
  );

  test(
    'invalid form never sends; 204 logout deduplicates submit and preserves business data',
    () async {
      final repository = _PasswordRepository();
      final cubit = ChangePasswordCubit(repository: repository);
      addTearDown(cubit.close);
      await cubit.submit('', 'short', 'different');
      expect(repository.calls, 0);
      expect(cubit.state.currentPasswordError, isNotNull);
      expect(cubit.state.newPasswordError, isNotNull);
      expect(cubit.state.confirmationError, isNotNull);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('contract_business_fixture', 'preserved');
      final request = cubit.submit(
        'OldPassword@123',
        'NewPassword@123',
        'NewPassword@123',
      );
      await cubit.submit(
        'OldPassword@123',
        'NewPassword@123',
        'NewPassword@123',
      );
      expect(repository.calls, 1);
      repository.response.complete();
      await request;
      expect(cubit.state.status, ChangePasswordStatus.success);
      expect(await TokenStorage.getToken(), isNull);
      expect(await TokenStorage.getAccountId(), isNull);
      expect(prefs.getString('contract_business_fixture'), 'preserved');
    },
  );

  test(
    'backend current-password message is inline; network failure never reports success',
    () async {
      final cubit = ChangePasswordCubit(
        repository: AuthRepository(
          dio: _http(400, data: {'loi': 'Mật khẩu hiện tại không đúng.'}),
        ),
      );
      addTearDown(cubit.close);
      await cubit.submit('wrong', 'NewPassword@123', 'NewPassword@123');
      expect(cubit.state.currentPasswordError, 'Mật khẩu hiện tại không đúng.');
      expect(await TokenStorage.getToken(), isNotNull);
      final network = ChangePasswordCubit(
        repository: AuthRepository(dio: _http(0, timeout: true)),
      );
      addTearDown(network.close);
      await network.submit('old', 'NewPassword@123', 'NewPassword@123');
      expect(network.state.status, ChangePasswordStatus.failure);
      expect(network.state.message, contains('kiểm tra mạng'));
    },
  );

  test(
    '401 clears session and a late success cannot log out a newer account',
    () async {
      final cubit = ChangePasswordCubit(
        repository: AuthRepository(dio: _http(401)),
      );
      addTearDown(cubit.close);
      await cubit.submit('old', 'NewPassword@123', 'NewPassword@123');
      expect(cubit.state.status, ChangePasswordStatus.loginRequired);
      expect(await TokenStorage.getToken(), isNull);
      await TokenStorage.saveToken('first-session');
      final repository = _PasswordRepository();
      final stale = ChangePasswordCubit(repository: repository);
      addTearDown(stale.close);
      final request = stale.submit('old', 'NewPassword@123', 'NewPassword@123');
      await TokenStorage.saveToken('newer-session');
      repository.response.complete();
      await request;
      expect(await TokenStorage.getToken(), 'newer-session');
      expect(stale.state.status, isNot(ChangePasswordStatus.success));
      expect(stale.state.loading, isFalse);
    },
  );

  testWidgets(
    'password success returns to login, clears stack, and shows Vietnamese notice',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _PasswordRepository();
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Account fixture')),
          ),
          GoRoute(
            path: AppRouter.changePassword,
            builder: (_, _) => ChangePasswordPage(repository: repository),
          ),
          GoRoute(
            path: AppRouter.login,
            builder: (_, _) => const Scaffold(body: Text('Login fixture')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
      );
      router.push(AppRouter.changePassword);
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'OldPassword@123');
      await tester.enterText(fields.at(1), 'NewPassword@123');
      await tester.enterText(fields.at(2), 'NewPassword@123');
      expect(find.byType(AppTextField), findsNWidgets(3));
      expect(find.byTooltip('Hiện mật khẩu'), findsNWidgets(3));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(find.text('Cập nhật mật khẩu'));
      await tester.tap(find.text('Cập nhật mật khẩu'));
      await tester.pump();
      expect(repository.calls, 1);
      expect(find.text('Đang cập nhật mật khẩu...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(SnapButtonLoader), findsNothing);
      expect(
        tester.getRect(
          find.byKey(const ValueKey('change-password-loading-barrier')),
        ),
        const Rect.fromLTWH(0, 0, 320, 640),
      );
      expect(
        tester
            .widget<PrimaryButton>(find.byType(PrimaryButton))
            .showLoadingAnimation,
        isFalse,
      );
      expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((field) => field.enabled == false),
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(ChangePasswordPage), findsOneWidget);
      expect(repository.calls, 1);
      repository.response.complete();
      await tester.pumpAndSettle();
      expect(find.text('Login fixture'), findsOneWidget);
      expect(
        find.text('Đổi mật khẩu thành công. Vui lòng đăng nhập lại.'),
        findsOneWidget,
      );
      expect(router.canPop(), isFalse);
      expect(find.text('Đang cập nhật mật khẩu...'), findsNothing);
      expect(await TokenStorage.getToken(), isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'journal maps backend totals, nullable fields, and all business statuses without invented amounts',
    () async {
      const statuses = [
        'CHO_KY',
        'DA_KY',
        'CHO_BAN_GIAO',
        'DANG_THUE',
        'CHO_HOAN_TRA',
        'HOAN_THANH',
        'DA_HUY',
        'FUTURE_STATUS',
      ];
      final dio = Dio();
      final paths = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            paths.add(request.path);
            expect(request.queryParameters, isEmpty);
            if (request.path == '/api/hop-dong/cua-toi/nhat-ky') {
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'soHopDongDaDat': 47,
                    'soHopDongDaHuy': 13,
                    'tongTienDaThanhToan': 9876543.25,
                    'lichSu': statuses.map(_row).toList(),
                  },
                ),
              );
            } else {
              handler.reject(
                DioException(
                  requestOptions: request,
                  response: Response(requestOptions: request, statusCode: 503),
                ),
              );
            }
          },
        ),
      );
      final journal = await ContractListRepository(dio: dio).getJournal();
      expect(journal.bookedCount, 47);
      expect(journal.cancelledCount, 13);
      expect(journal.totalPaid, 9876543.25);
      expect(journal.contracts.map((row) => row.status), [
        ContractStatus.pending,
        ContractStatus.pending,
        ContractStatus.pending,
        ContractStatus.active,
        ContractStatus.active,
        ContractStatus.completed,
        ContractStatus.cancelled,
        ContractStatus.all,
      ]);
      final first = journal.contracts.first;
      expect(first.pickupDate, isNull);
      expect(first.returnDate, isNull);
      expect(first.imagePath, '');
      expect(first.deviceCount, 3);
      expect(first.totalAmount, 1000000);
      expect(first.depositAmount, 500000);
      expect(first.paidAmount, 125000);
      expect(paths.first, '/api/hop-dong/cua-toi/nhat-ky');
      expect(paths, isNot(contains('/api/hop-dong/cua-toi')));
      final nullable =
          await ContractListRepository(
            dio: _http(
              200,
              data: {
                'soHopDongDaDat': null,
                'soHopDongDaHuy': null,
                'tongTienDaThanhToan': null,
                'lichSu': [],
              },
            ),
          ).getJournal();
      expect(nullable.totalPaid, isNull);
      expect(nullable.bookedCount, isNull);
    },
  );

  test(
    'journal filters stay local and keep response totals; session change clears snapshot',
    () async {
      final repository = _JournalRepository();
      final bloc = ContractListBloc(repository: repository, journal: true);
      addTearDown(bloc.close);
      await _load(bloc);
      final changed = bloc.stream.firstWhere(
        (state) => state.selectedFilter == ContractStatus.cancelled,
      );
      bloc.add(const ChangeContractStatusFilter(ContractStatus.cancelled));
      await changed;
      expect(repository.reads, 1);
      expect(bloc.state.journal!.totalPaid, 7654321);
      repository.pending = Completer<RentalJournal>();
      final cleared = bloc.stream.firstWhere((state) => state.journal == null);
      await TokenStorage.deleteToken();
      await cleared;
      expect(bloc.state.allContracts, isEmpty);
      repository.pending!.complete(const RentalJournal());
    },
  );

  testWidgets(
    'journal fits 320px, keeps totals on filter, opens existing detail and refreshes on return',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final row =
          (await tester.runAsync(
            () =>
                ContractListRepository(
                  dio: _http(
                    200,
                    data: {
                      'soHopDongDaDat': 9,
                      'soHopDongDaHuy': 2,
                      'tongTienDaThanhToan': 7654321,
                      'lichSu': [_row('CHO_KY')],
                    },
                  ),
                ).getJournal(),
          ))!.contracts.single;
      final repository =
          _JournalRepository()
            ..snapshot = RentalJournal(
              bookedCount: 9,
              cancelledCount: 2,
              totalPaid: 7654321,
              contracts: [row],
            );
      final bloc = ContractListBloc(repository: repository, journal: true);
      addTearDown(bloc.close);
      await _load(bloc);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, _) => BlocProvider.value(
                  value: bloc,
                  child: const RentalJournalView(),
                ),
          ),
          GoRoute(
            path: '/contract/:id',
            builder:
                (_, state) => Scaffold(
                  body: Text('Detail ${state.pathParameters['id']}'),
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ContractListView), findsNothing);
      expect(find.text('Hoạt động thuê của bạn'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('journal-activity-chart')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journal-bar-2026-11')), findsOneWidget);
      expect(
        find.text(const AppMoneyFormatter().format(7654321)),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Đang xử lý'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Đang xử lý'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đang xử lý'));
      await tester.pumpAndSettle();
      expect(repository.reads, 1);
      expect(
        find.text(const AppMoneyFormatter().format(7654321)),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Xem chi tiết'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      expect(find.text('Ngày đặt thuê: 07/11/2026 • 08:30'), findsOneWidget);
      expect(
        find.text('Đã thanh toán: ${const AppMoneyFormatter().format(125000)}'),
        findsOneWidget,
      );
      await tester.tap(find.text('Xem chi tiết'));
      await tester.pumpAndSettle();
      expect(find.text('Detail HD-CHO_KY'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(repository.reads, greaterThan(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'journal groups creation dates newest first in Vietnam and keeps unknown dates out of chart months',
    () {
      ContractSummaryModel row(String id, DateTime? date) =>
          ContractSummaryModel(
            id: id,
            status: ContractStatus.pending,
            imagePath: '',
            deviceName: 'Thiết bị thử nghiệm',
            packageInfo: '',
            pickupDate: null,
            returnDate: null,
            branchName: '',
            totalAmount: null,
            bookedAt: date,
          );
      final input = [
        row('unknown', null),
        row('october', DateTime.parse('2026-10-02T09:00:00')),
        row('vietnam-november', DateTime.parse('2026-10-31T18:00:00Z')),
        row('latest', DateTime.parse('2026-11-07T01:30:00Z')),
      ];
      final groups = RentalJournalViewData.groupByMonth(input);
      expect(groups.map((group) => group.month), [
        DateTime(2026, 11),
        DateTime(2026, 10),
        null,
      ]);
      expect(groups.first.contracts.map((row) => row.id), [
        'latest',
        'vietnam-november',
      ]);
      expect(
        groups
            .where((group) => group.month != null)
            .map((group) => group.contracts.length),
        [2, 1],
      );
      expect(input.first.id, 'unknown');
      expect(RentalJournalViewData.groupByMonth([]), isEmpty);
    },
  );

  testWidgets(
    'password overlay closes on backend failure and disappears safely on dispose',
    (tester) async {
      final repository = _PasswordRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ChangePasswordPage(repository: repository),
        ),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'OldPassword@123');
      await tester.enterText(fields.at(1), 'NewPassword@123');
      await tester.enterText(fields.at(2), 'NewPassword@123');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(find.text('Cập nhật mật khẩu'));
      await tester.tap(find.text('Cập nhật mật khẩu'));
      await tester.pump();
      expect(find.text('Đang cập nhật mật khẩu...'), findsOneWidget);
      repository.response.completeError(
        const ChangePasswordFailure(
          message: 'Mật khẩu hiện tại không đúng.',
          currentPasswordError: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đang cập nhật mật khẩu...'), findsNothing);
      expect(
        find.byKey(const ValueKey('change-password-loading-barrier')),
        findsNothing,
      );
      expect(find.text('Mật khẩu hiện tại không đúng.'), findsOneWidget);
      expect(await TokenStorage.getToken(), isNotNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'journal retries error into a real empty state without chart bars',
    (tester) async {
      final repository = _JournalRepository()..fail = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: RentalJournalPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Không thể kết nối đến máy chủ.'), findsOneWidget);
      repository.fail = false;
      repository.snapshot = const RentalJournal(
        bookedCount: 0,
        cancelledCount: 0,
        totalPaid: 0,
      );
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(repository.reads, 2);
      expect(
        find.byKey(const ValueKey('journal-activity-chart')),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.text('Hành trình thuê của bạn bắt đầu từ đây'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Hành trình thuê của bạn bắt đầu từ đây'),
        findsOneWidget,
      );
      expect(find.text('Khám phá thiết bị'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'journal pull to refresh waits for API state and updates server overview',
    (tester) async {
      final repository = _JournalRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: RentalJournalPage(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      repository.pending = Completer<RentalJournal>();
      await tester.drag(
        find.byKey(const ValueKey('rental-journal-scroll')),
        const Offset(0, 400),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(repository.reads, 2);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      repository.pending!.complete(
        const RentalJournal(
          bookedCount: 15,
          cancelledCount: 4,
          totalPaid: 12345678,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(const AppMoneyFormatter().format(12345678)),
        findsOneWidget,
      );
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'missing journal endpoint is an error and never triggers a fabricated fallback',
    () async {
      final paths = <String>[];
      final repository = ContractListRepository(
        dio: _http(404, inspect: (request) => paths.add(request.path)),
      );
      await expectLater(
        repository.getJournal(),
        throwsA(
          predicate((error) => error.toString().contains('chưa khả dụng')),
        ),
      );
      expect(paths, ['/api/hop-dong/cua-toi/nhat-ky']);
    },
  );
}
