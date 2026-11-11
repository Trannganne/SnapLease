import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/core/widgets/app_text.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'package:rentcam/features/payment/bloc/payment_success_status_cubit.dart';
import 'package:rentcam/features/payment/presentation/payment_success_page.dart';

// All contract responses are synthetic; no live API or payment is executed.
class _Contracts extends ContractRepository {
  final pending = <Completer<Map<String, dynamic>>>[];
  final ids = <String>[];

  @override
  Future<Map<String, dynamic>> getContractById(String id) {
    ids.add(id);
    final result = Completer<Map<String, dynamic>>();
    pending.add(result);
    return result.future;
  }
}

ContractModel _snapshot({String id = 'UNIT_CONTRACT'}) => ContractModel(
  contractId: id,
  status: 'DA_KY',
  date: DateTime(2026, 11, 11),
  lessorName: 'Unit store',
  lessorAddress: '',
  lessorPhone: '',
  lesseeName: 'Unit customer',
  lesseeId: '',
  lesseePhone: '',
  deviceName: 'Unit camera',
  deviceModel: '',
  quantity: 1,
  pricePerDay: 100000,
  pickupDate: DateTime(2026, 12, 1, 9),
  returnDate: DateTime(2026, 12, 3, 9),
  rentalDays: 2,
  branchName: 'Unit branch',
  rentalTotal: 200000,
  deposit: 1000000,
  totalAmount: 1200000,
);

Map<String, dynamic> _response(String? status, {String id = 'UNIT_CONTRACT'}) =>
    {'maHopDong': id, 'trangThai': status};

String _badge(WidgetTester tester) =>
    tester
        .widget<AppText>(
          find.byKey(const ValueKey('payment-success-contract-status')),
        )
        .text;

Future<void> _open(
  WidgetTester tester,
  _Contracts repository, {
  ContractModel? contract,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PaymentSuccessPage(
        contract: contract ?? _snapshot(),
        contractRepository: repository,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final entry
      in {
        'CHO_KY': 'Chờ ký',
        'DA_KY': 'Đã ký',
        'CHO_BAN_GIAO': 'Chờ bàn giao',
        'DANG_THUE': 'Đang thuê',
        'CHO_HOAN_TRA': 'Chờ hoàn trả',
        'HOAN_THANH': 'Hoàn tất',
        'DA_HUY': 'Đã hủy',
      }.entries) {
    testWidgets('paid deposit keeps backend contract badge ${entry.key}', (
      tester,
    ) async {
      final repository = _Contracts();
      final snapshot = _snapshot();
      await _open(tester, repository, contract: snapshot);
      expect(repository.ids, ['UNIT_CONTRACT']);
      // The old DA_KY snapshot is not used while the fresh GET is pending.
      expect(_badge(tester), 'Không rõ');
      repository.pending.single.complete(_response(entry.key));
      await tester.pumpAndSettle();
      expect(_badge(tester), entry.value);
      expect(find.text('Chờ thanh toán'), findsNothing);
      expect(find.text('Đã thanh toán cọc'), findsOneWidget);
      expect(find.text('Thanh toán tiền cọc thành công'), findsOneWidget);
      expect(snapshot.status, 'DA_KY');
      expect(snapshot.deposit, 1000000);
      expect(snapshot.rentalTotal, 200000);
      expect(repository.ids, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    'failure',
    'different contract',
    'unknown status',
    'missing status',
  ]) {
    testWidgets(
      '$scenario never falls back to an old or payment-derived badge',
      (tester) async {
        final repository = _Contracts();
        await _open(tester, repository);
        if (scenario == 'failure') {
          repository.pending.single.completeError(
            StateError('Unit network failure'),
          );
        } else {
          repository.pending.single.complete(
            _response(
              scenario == 'missing status'
                  ? null
                  : scenario == 'unknown status'
                  ? 'THANH_CONG'
                  : 'DANG_THUE',
              id:
                  scenario == 'different contract'
                      ? 'OTHER_CONTRACT'
                      : 'UNIT_CONTRACT',
            ),
          );
        }
        await tester.pumpAndSettle();
        expect(_badge(tester), 'Không rõ');
        expect(find.text('Chờ thanh toán'), findsNothing);
        expect(find.text('Đã thanh toán cọc'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'reusing the page for another contract ignores a late old response',
    (tester) async {
      final repository = _Contracts();
      await _open(tester, repository);
      await _open(
        tester,
        repository,
        contract: _snapshot(id: 'OTHER_CONTRACT'),
      );
      expect(repository.ids, ['UNIT_CONTRACT', 'OTHER_CONTRACT']);
      repository.pending[1].complete(
        _response('DANG_THUE', id: 'OTHER_CONTRACT'),
      );
      await tester.pumpAndSettle();
      expect(_badge(tester), 'Đang thuê');
      repository.pending[0].complete(_response('CHO_BAN_GIAO'));
      await tester.pumpAndSettle();
      expect(_badge(tester), 'Đang thuê');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'latest status read wins; a disposed Cubit ignores pending responses',
    () async {
      final repository = _Contracts();
      final cubit = PaymentSuccessStatusCubit(repository: repository);
      final first = cubit.load('UNIT_CONTRACT');
      final second = cubit.load('OTHER_CONTRACT');
      repository.pending[1].complete(_response('DA_KY', id: 'OTHER_CONTRACT'));
      await second;
      repository.pending[0].complete(_response('CHO_BAN_GIAO'));
      await first;
      expect(cubit.state, 'DA_KY');
      final last = cubit.load('UNIT_CONTRACT');
      await cubit.close();
      repository.pending[2].complete(_response('DANG_THUE'));
      await last;
    },
  );

  test(
    'status refresh only GETs the requested contract through the existing repository',
    () async {
      final dio = Dio();
      final calls = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            calls.add(request);
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: _response('CHO_BAN_GIAO'),
              ),
            );
          },
        ),
      );
      final cubit = PaymentSuccessStatusCubit(
        repository: ContractRepository(dio: dio),
      );
      await cubit.load('UNIT_CONTRACT');
      expect(cubit.state, 'CHO_BAN_GIAO');
      expect(calls.single.method, 'GET');
      expect(calls.single.path, '/api/hop-dong/UNIT_CONTRACT');
      await cubit.close();
    },
  );
}
