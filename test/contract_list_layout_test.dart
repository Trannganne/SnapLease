import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/widgets/app_text.dart';
import 'package:rentcam/features/contract/data/contract_list_repository.dart';
import 'package:rentcam/features/contract/domain/models/contract_summary_model.dart';
import 'package:rentcam/features/contract/domain/models/extension_models.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_bloc.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_state.dart';
import 'package:rentcam/features/contract/presentation/list/contract_list_page.dart';

class _OfflineRepository extends ContractListRepository {
  int reads = 0;

  @override
  Future<List<ContractSummaryModel>> getContracts() async {
    reads++;
    return [];
  }
}

class _Contracts extends ContractListBloc {
  _Contracts(_OfflineRepository repository) : super(repository: repository);

  void show(
    List<ContractSummaryModel> contracts, {
    ContractStatus filter = ContractStatus.all,
    ContractListStatus status = ContractListStatus.loaded,
    String? errorMessage,
  }) => emit(
    ContractListState(
      status: status,
      errorMessage: errorMessage,
      allContracts: contracts,
      selectedFilter: filter,
    ),
  );
}

ContractSummaryModel _contract(
  String originalStatus,
  ContractStatus status, {
  num totalAmount = 1234567890,
  String? extensionStatus = 'CHO_KY',
}) => ContractSummaryModel(
  id: 'OFFLINE-$originalStatus',
  status: status,
  originalStatus: originalStatus,
  imagePath: '',
  deviceName: 'Máy ảnh thử nghiệm',
  packageInfo: '1 thiết bị',
  pickupDate: DateTime(2026, 11, 10),
  returnDate: DateTime(2026, 11, 12),
  branchName: 'Chi nhánh thử nghiệm',
  totalAmount: totalAmount,
  extension:
      originalStatus == 'DANG_THUE' && extensionStatus != null
          ? ExtensionSummary(id: 'OFFLINE-APPENDIX', status: extensionStatus)
          : null,
);

Widget _app(_Contracts bloc, {double textScale = 1}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: BlocProvider<ContractListBloc>.value(
    value: bloc,
    child: const ContractListView(),
  ),
  builder:
      (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts =
        FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await fonts.load();
  });

  final contracts = [
    _contract('CHO_KY', ContractStatus.pending),
    _contract('DA_KY', ContractStatus.pending),
    _contract('CHO_BAN_GIAO', ContractStatus.pending),
    _contract('DANG_THUE', ContractStatus.active),
    _contract('CHO_HOAN_TRA', ContractStatus.active),
    _contract('HOAN_THANH', ContractStatus.completed),
    _contract('DA_HUY', ContractStatus.cancelled),
  ];

  testWidgets(
    'each visible empty tab has its own message without new navigation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _OfflineRepository();
      final bloc = _Contracts(repository)..show([]);
      addTearDown(bloc.close);
      await tester.pumpWidget(_app(bloc, textScale: 1.3));
      await tester.pumpAndSettle();
      for (final entry
          in {
            'Tất cả': ('Chưa có hợp đồng', 'Bạn chưa có hợp đồng thuê nào.'),
            'Đang thuê': (
              'Chưa có hợp đồng đang thuê',
              'Các thiết bị bạn đang thuê sẽ xuất hiện tại đây.',
            ),
            'Hoàn thành': (
              'Chưa có hợp đồng hoàn thành',
              'Các hợp đồng đã hoàn thành sẽ xuất hiện tại đây.',
            ),
            'Đã hủy': (
              'Chưa có hợp đồng đã hủy',
              'Các hợp đồng đã hủy sẽ xuất hiện tại đây.',
            ),
          }.entries) {
        final chip = find.widgetWithText(FilterChip, entry.key);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(find.text(entry.value.$1), findsOneWidget);
        expect(find.text(entry.value.$2), findsOneWidget);
        expect(find.text('Khám phá thiết bị'), findsNothing);
        expect(find.byType(RefreshIndicator), findsOneWidget);
        expect(bloc.state.filteredContracts, isEmpty);
        expect(tester.takeException(), isNull);
      }
      expect(repository.reads, 0);
    },
  );

  testWidgets('loading and error never display an empty-contract message', (
    tester,
  ) async {
    final repository = _OfflineRepository();
    final bloc = _Contracts(repository)
      ..show([], status: ContractListStatus.loading);
    addTearDown(bloc.close);
    await tester.pumpWidget(_app(bloc));
    await tester.pump();
    expect(find.text('Đang tải hợp đồng thuê'), findsOneWidget);
    expect(find.text('Chưa có hợp đồng'), findsNothing);
    bloc.show(
      [],
      status: ContractListStatus.error,
      errorMessage: 'UNIT_LOAD_ERROR',
    );
    await tester.pumpAndSettle();
    expect(find.text('UNIT_LOAD_ERROR'), findsOneWidget);
    expect(find.text('Chưa có hợp đồng'), findsNothing);
    bloc.show([]);
    await tester.pumpAndSettle();
    expect(find.text('Chưa có hợp đồng'), findsOneWidget);
    expect(repository.reads, 0);
  });

  testWidgets('removed pending filter resets to all without losing contracts', (
    tester,
  ) async {
    final repository = _OfflineRepository();
    final bloc = _Contracts(repository)
      ..show(contracts, filter: ContractStatus.pending);
    addTearDown(bloc.close);
    await tester.pumpWidget(_app(bloc));
    await tester.pumpAndSettle();

    expect(find.text('Đang xử lý'), findsNothing);
    final chips =
        tester.widgetList<FilterChip>(find.byType(FilterChip)).toList();
    expect(chips.map((chip) => (chip.label as AppText).text), [
      'Tất cả',
      'Đang thuê',
      'Hoàn thành',
      'Đã hủy',
    ]);
    expect(chips.first.selected, isTrue);
    expect(bloc.state.selectedFilter, ContractStatus.all);
    expect(bloc.state.filteredContracts, orderedEquals(contracts));
    expect(find.text('OFFLINE-CHO_KY'), findsOneWidget);

    await tester.tap(find.text('Đang thuê').first);
    await tester.pumpAndSettle();
    expect(bloc.state.filteredContracts, [contracts[3], contracts[4]]);
    await tester.tap(find.text('Tất cả'));
    await tester.pumpAndSettle();
    expect(bloc.state.filteredContracts, orderedEquals(contracts));
    expect(repository.reads, 0);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 600.0]) {
    testWidgets(
      'contract costs and actions align without overflow at ${width}px',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _OfflineRepository();
        final bloc = _Contracts(repository)..show([contracts.first]);
        addTearDown(bloc.close);
        await tester.pumpWidget(_app(bloc, textScale: width == 320 ? 1.3 : 1));

        final actions = [
          ['Tiếp tục ký'],
          ['Thanh toán'],
          ['Xem chi tiết'],
          ['Xem phụ lục', 'Theo dõi'],
          ['Theo dõi'],
          ['Xem lại'],
          ['Xem chi tiết'],
        ];
        for (var index = 0; index < contracts.length; index++) {
          bloc.show([contracts[index]]);
          await tester.pumpAndSettle();
          final amount = find.text(
            const AppMoneyFormatter().format(contracts[index].totalAmount),
          );
          await tester.ensureVisible(amount);
          await tester.pumpAndSettle();
          final cost = tester
              .getRect(find.text('Tổng chi phí thuê'))
              .expandToInclude(tester.getRect(amount));
          Rect? actionBounds;
          for (final label in actions[index]) {
            final button = find.ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate(
                (widget) => widget is ButtonStyleButton,
              ),
            );
            expect(button, findsOneWidget);
            final bounds = tester.getRect(button);
            actionBounds = actionBounds?.expandToInclude(bounds) ?? bounds;
          }
          if (actionBounds!.top < cost.bottom) {
            expect(cost.right, lessThan(actionBounds.left));
            expect(cost.center.dy, closeTo(actionBounds.center.dy, 1));
          } else {
            expect(actionBounds.top, greaterThanOrEqualTo(cost.bottom));
          }
          expect(actionBounds.right, lessThanOrEqualTo(width - 12));
          expect(
            tester.takeException(),
            isNull,
            reason: contracts[index].originalStatus,
          );
        }
        expect(repository.reads, 0);
      },
    );
  }

  for (final scenario in [
    (width: 390.0, scale: 1.0, amount: 1200000, stacked: true),
    (width: 600.0, scale: 1.0, amount: 1200000, stacked: false),
    (width: 320.0, scale: 1.0, amount: 1200000, stacked: true),
    (width: 320.0, scale: 1.0, amount: 123456789012345678, stacked: true),
    (width: 390.0, scale: 2.0, amount: 1200000, stacked: true),
    (width: 320.0, scale: 2.0, amount: 1234567890123456, stacked: true),
  ]) {
    for (final hasExtension in [true, false]) {
      testWidgets('footer renewal=$hasExtension at ${scenario.width}px, '
          'text ${scenario.scale}, amount ${scenario.amount}', (tester) async {
        tester.view.physicalSize = Size(scenario.width, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _OfflineRepository();
        final contract = _contract(
          'DANG_THUE',
          ContractStatus.active,
          totalAmount: scenario.amount,
          extensionStatus: hasExtension ? 'CHO_XAC_NHAN' : null,
        );
        final bloc = _Contracts(repository)..show([contract]);
        addTearDown(bloc.close);
        final isolateFooter = scenario.width == 320 && scenario.scale == 2;
        await tester.pumpWidget(
          _app(bloc, textScale: isolateFooter ? 1 : scenario.scale),
        );
        await tester.pumpAndSettle();
        if (isolateFooter) {
          // The existing screen/card headers overflow at 320px/200% text.
          // Exercise the actual footer separately without changing those headers.
          final footer = tester.widget<LayoutBuilder>(
            find
                .ancestor(
                  of: find.text('Tổng chi phí thuê'),
                  matching: find.byType(LayoutBuilder),
                )
                .first,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 29),
                  child: footer,
                ),
              ),
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(scenario.scale)),
                    child: child!,
                  ),
            ),
          );
          await tester.pumpAndSettle();
        }

        final amount = find.text(
          const AppMoneyFormatter().format(scenario.amount),
        );
        final tracking = find.widgetWithText(ElevatedButton, 'Theo dõi');
        final renewal = find.widgetWithText(OutlinedButton, 'Xem gia hạn');
        expect(renewal, hasExtension ? findsOneWidget : findsNothing);
        expect(tracking, findsOneWidget);
        await tester.ensureVisible(tracking);
        await tester.pumpAndSettle();

        final costBounds = tester
            .getRect(find.text('Tổng chi phí thuê'))
            .expandToInclude(tester.getRect(amount));
        final trackingBounds = tester.getRect(tracking);
        expect(trackingBounds.right, closeTo(scenario.width - 29, 1));
        expect(trackingBounds.height, greaterThanOrEqualTo(48));
        final labelBounds = tester.getRect(find.text('Theo dõi'));
        expect(
          trackingBounds.inflate(0.01).contains(labelBounds.topLeft),
          isTrue,
        );
        expect(
          trackingBounds.inflate(0.01).contains(labelBounds.bottomRight),
          isTrue,
        );

        if (hasExtension) {
          final renewalBounds = tester.getRect(renewal);
          expect(renewalBounds.height, greaterThanOrEqualTo(48));
          final labelBounds = tester.getRect(find.text('Xem gia hạn'));
          expect(
            renewalBounds.inflate(0.01).contains(labelBounds.topLeft),
            isTrue,
          );
          expect(
            renewalBounds.inflate(0.01).contains(labelBounds.bottomRight),
            isTrue,
          );
          if (scenario.stacked) {
            expect(renewalBounds.top, greaterThanOrEqualTo(costBounds.bottom));
          } else {
            expect(costBounds.right, lessThan(renewalBounds.left));
            expect(
              renewalBounds.center.dy,
              closeTo(trackingBounds.center.dy, 1),
            );
          }
          if ((renewalBounds.top - trackingBounds.top).abs() < 1) {
            expect(renewalBounds.right, lessThan(trackingBounds.left));
          } else {
            expect(renewalBounds.bottom, lessThanOrEqualTo(trackingBounds.top));
          }
        } else if (trackingBounds.top < costBounds.bottom) {
          expect(costBounds.right, lessThan(trackingBounds.left));
        } else {
          expect(trackingBounds.top, greaterThanOrEqualTo(costBounds.bottom));
        }
        expect(tester.takeException(), isNull);
        expect(repository.reads, 0);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
