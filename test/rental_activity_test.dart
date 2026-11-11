import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/domain/models/handover_models.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'package:rentcam/features/home/domain/rental_activity.dart';
import 'package:rentcam/features/home/data/rental_activity_repository.dart';
import 'package:rentcam/features/home/bloc/rental_activity_cubit.dart';
import 'package:rentcam/features/home/presentation/rental_activity_page.dart';

ContractModel activityContract({
  String id = 'OWNED',
  String status = 'DANG_THUE',
  String branchName = 'Chi nhánh mẫu',
  bool allowed = true,
  List<Map<String, dynamic>> extensions = const [],
  List<AssignedContractDevice> devices = const [],
}) => ContractModel(
  contractId: id,
  date: DateTime(2026),
  lessorName: 'SNAPLEASE',
  lessorAddress: '',
  lessorPhone: '',
  lesseeName: 'Khách kiểm thử',
  lesseeId: '',
  lesseePhone: '',
  deviceName: 'Máy ảnh mẫu',
  deviceModel: '',
  quantity: 1,
  pricePerDay: 100,
  pickupDate: DateTime(2099, 1),
  returnDate: DateTime(2099, 2),
  rentalDays: 2,
  branchName: branchName,
  rentalTotal: 200,
  deposit: 300,
  totalAmount: 500,
  status: status,
  canExtend: allowed,
  extensions: extensions,
  assignedDevices: devices,
);

class ActivityFake extends RentalActivityRepository {
  ActivityFake(this.contracts);
  List<ContractModel> contracts;
  Completer<List<ContractModel>>? pending;
  @override
  Future<List<ContractModel>> load(RentalActivityKind kind) async =>
      pending?.future ?? contracts;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('settlement excludes initial signing/deposit and active rental', () {
    final entries = rentalActivityEntries(RentalActivityKind.settlement, [
      activityContract(status: 'CHO_KY'),
      activityContract(),
      activityContract(status: 'CHO_HOAN_TRA'),
      activityContract(status: 'HOAN_THANH'),
    ], DateTime(2026));
    expect(entries.map((entry) => entry.contract.status), [
      'CHO_HOAN_TRA',
      'HOAN_THANH',
    ]);
  });
  test(
    'renewal uses existing backend grant, delivery and pending-request rules',
    () {
      final device = AssignedContractDevice(
        detailId: 'DETAIL',
        deviceId: 'DEVICE',
        modelId: 'MODEL',
        handedOverAt: DateTime(2099, 1),
      );
      final entries = rentalActivityEntries(RentalActivityKind.renewal, [
        activityContract(id: 'ELIGIBLE', devices: [device]),
        activityContract(id: 'NO_GRANT', allowed: false, devices: [device]),
        activityContract(id: 'NO_DELIVERY'),
        activityContract(
          id: 'PENDING',
          devices: [device],
          extensions: [
            {'trangThai': 'CHO_XAC_NHAN'},
          ],
        ),
        activityContract(
          id: 'RETURNED',
          status: 'CHO_HOAN_TRA',
          devices: [device],
        ),
      ], DateTime(2099, 1, 2));
      expect(entries.map((entry) => entry.contract.contractId), ['ELIGIBLE']);
    },
  );
  test('history exposes every backend appendix, not only the latest', () {
    final entries = rentalActivityEntries(RentalActivityKind.renewalHistory, [
      activityContract(
        extensions: [
          {
            'maPhuLuc': 'FIRST',
            'trangThai': 'TU_CHOI',
            'ngayLap': '2026-01-01',
          },
          {
            'maPhuLuc': 'SECOND',
            'trangThai': 'DA_HIEU_LUC',
            'ngayLap': '2026-02-01',
          },
        ],
      ),
    ], DateTime(2026));
    expect(entries.map((e) => e.appendixId), ['SECOND', 'FIRST']);
    expect(entries.last.title, contains('bị từ chối'));
  });
  test(
    'handover history uses actual timestamps, not assignment or planned dates',
    () {
      final entries = rentalActivityEntries(
        RentalActivityKind.handoverHistory,
        [
          activityContract(
            devices: [
              const AssignedContractDevice(
                detailId: 'ASSIGNED',
                deviceId: 'UNDELIVERED',
                modelId: 'MODEL',
              ),
              AssignedContractDevice(
                detailId: 'DONE',
                deviceId: 'DEVICE',
                modelId: 'MODEL',
                serial: 'OFFLINE_SERIAL',
                handedOverAt: DateTime(2026, 1, 1),
                returnedAt: DateTime(2026, 1, 3),
              ),
            ],
          ),
        ],
        DateTime(2026),
      );
      expect(entries.map((e) => e.title), [
        'Nhận trả thiết bị',
        'Bàn giao thiết bị',
      ]);
      expect(
        entries.every((e) => e.description.contains('OFFLINE_SERIAL')),
        isTrue,
      );
    },
  );
  test(
    'session invalidation clears entries and discards late account data',
    () async {
      final fake = ActivityFake([activityContract(status: 'HOAN_THANH')]);
      final cubit = RentalActivityCubit(RentalActivityKind.settlement, fake);
      await cubit.load();
      expect(cubit.state.entries, hasLength(1));
      fake.pending = Completer<List<ContractModel>>();
      final oldRead = cubit.load();
      final cleanup = Completer<void>();
      TokenStorage.beforeSessionChange = () => cleanup.future;
      final change = TokenStorage.saveToken('offline-session-B');
      expect(cubit.state.entries, isEmpty);
      fake.pending!.complete([
        activityContract(id: 'STALE_A', status: 'HOAN_THANH'),
      ]);
      await oldRead;
      expect(cubit.state.entries, isEmpty);
      await cubit.close();
      TokenStorage.beforeSessionChange = null;
      cleanup.complete();
      await change;
    },
  );
  test(
    'repository reads only owned IDs and rejects a mismatched detail response',
    () async {
      final dio = Dio();
      addTearDown(dio.close);
      final requests = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add('${options.method} ${options.path}');
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data:
                    options.path.endsWith('/cua-toi')
                        ? [
                          {'maHopDong': 'OWNED', 'trangThai': 'HOAN_THANH'},
                        ]
                        : {'maHopDong': 'OTHER_ACCOUNT'},
              ),
            );
          },
        ),
      );
      await expectLater(
        RentalActivityRepository(dio: dio).load(RentalActivityKind.settlement),
        throwsFormatException,
      );
      expect(requests, [
        'GET /api/hop-dong/cua-toi',
        'GET /api/hop-dong/OWNED',
      ]);
    },
  );

  for (final kind in RentalActivityKind.values) {
    testWidgets('${kind.name} presents a real empty state without writes', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RentalActivityPage(kind: kind, repository: ActivityFake([])),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Chưa có dữ liệu ${kind.title.toLowerCase()}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final kind in [
    RentalActivityKind.settlement,
    RentalActivityKind.renewalHistory,
    RentalActivityKind.handoverHistory,
  ]) {
    testWidgets('${kind.name} fits 320px with large text and truthful badges', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final contracts = [
        activityContract(
          id: 'OFFLINE-CONTRACT-WITH-A-LONG-REFERENCE-001',
          status: 'HOAN_THANH',
          branchName: 'Chi nhánh thử nghiệm với tên dài trên màn hình nhỏ',
          extensions: [
            {
              'maPhuLuc': 'KNOWN',
              'trangThai': 'CHO_KY',
              'ngayLap': '2026-11-10T02:00:00Z',
            },
            {
              'maPhuLuc': 'UNKNOWN',
              'trangThai': 'FUTURE_STATUS',
              'ngayLap': '2026-11-09T02:00:00Z',
              'ghiChu': 'Đã hoàn tất',
            },
          ],
          devices: [
            AssignedContractDevice(
              detailId: 'DETAIL',
              deviceId: 'DEVICE',
              modelId: 'MODEL',
              serial: 'OFFLINE-SERIAL-WITH-A-LONG-REFERENCE-0123456789',
              handedOverAt: DateTime.utc(2026, 11, 8, 2),
              returnedAt: DateTime.utc(2026, 11, 10, 4),
            ),
          ],
        ),
        activityContract(id: 'AWAITING-SETTLEMENT', status: 'CHO_HOAN_TRA'),
      ];
      final entries = rentalActivityEntries(kind, contracts, DateTime(2026));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
          home: RentalActivityPage(
            kind: kind,
            repository: ActivityFake(contracts),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(kind.title),
        ),
        findsOneWidget,
      );
      expect(find.text(kind.title), findsOneWidget);
      expect(find.text('SnapLease'), findsNothing);
      if (kind == RentalActivityKind.handoverHistory) {
        expect(find.byIcon(Icons.assignment_return_outlined), findsOneWidget);
      }
      for (final entry in entries) {
        final tile = find.byKey(
          ValueKey(
            'activity-${entry.contract.contractId}-${entry.appendixId ?? entry.title}-${entry.occurredAt}',
          ),
        );
        await tester.scrollUntilVisible(tile, 180);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: tile, matching: find.text(entry.description)),
          findsOneWidget,
        );
        final badge = find.descendant(
          of: tile,
          matching: find.byKey(
            ValueKey(
              'activity-status-${entry.contract.contractId}-${entry.appendixId ?? ''}',
            ),
          ),
        );
        expect(
          badge,
          entry.appendixId == 'KNOWN' ||
                  (kind == RentalActivityKind.settlement &&
                      entry.contract.status == 'HOAN_THANH')
              ? findsOneWidget
              : findsNothing,
        );
        final bounds = tester.getRect(tile);
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final kind in [
    RentalActivityKind.settlement,
    RentalActivityKind.renewal,
    RentalActivityKind.renewalHistory,
    RentalActivityKind.handoverHistory,
  ]) {
    testWidgets(
      '${kind.name} opens the existing matching contract destination',
      (tester) async {
        final fake = ActivityFake([
          activityContract(
            status:
                kind == RentalActivityKind.renewal ? 'DANG_THUE' : 'HOAN_THANH',
            extensions: [
              {'maPhuLuc': 'APPENDIX', 'trangThai': 'TU_CHOI'},
            ],
            devices: [
              AssignedContractDevice(
                detailId: 'DETAIL',
                deviceId: 'DEVICE',
                modelId: 'MODEL',
                handedOverAt: DateTime(2026),
              ),
            ],
          ),
        ]);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder:
                  (_, _) => RentalActivityPage(kind: kind, repository: fake),
            ),
            GoRoute(
              path: '/contract/:id/settlement',
              builder:
                  (_, state) =>
                      Text('settlement:${state.pathParameters['id']}'),
            ),
            GoRoute(
              path: '/contract/tracking',
              builder:
                  (_, state) => Text(
                    'handover:${(state.extra as ContractModel).contractId}',
                  ),
            ),
            GoRoute(
              path: '/contract/:id',
              builder:
                  (_, state) => Text(
                    state.uri.queryParameters['appendixId'] == null
                        ? 'renewal:${state.pathParameters['id']}'
                        : 'history:${state.uri.queryParameters['appendixId']}',
                  ),
            ),
          ],
        );
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        expect(
          find.text(switch (kind) {
            RentalActivityKind.settlement => 'settlement:OWNED',
            RentalActivityKind.renewal => 'renewal:OWNED',
            RentalActivityKind.handoverHistory => 'handover:OWNED',
            _ => 'history:APPENDIX',
          }),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
        router.dispose();
      },
    );
  }
}
