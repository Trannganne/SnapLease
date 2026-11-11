import 'package:rentcam/core/network/customer_error_message.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/contract_detail_data.dart';
import '../../data/repositories/contract_repository.dart';
import 'dart:async';
import 'package:rentcam/core/storage/token_storage.dart';
import '../../../notification/data/push_service.dart';
import '../../domain/models/settlement_view.dart';
import '../../../payment/data/payment_repository.dart';
import 'package:uuid/uuid.dart';
import '../../domain/models/contract_cancellation_summary.dart';

class CancellationActionState {
  final bool busy;
  final bool uncertain;
  final bool confirmed;
  final String? error;
  final String? reason;
  const CancellationActionState({
    this.busy = false,
    this.uncertain = false,
    this.confirmed = false,
    this.error,
    this.reason,
  });
}

class HandoverConfirmationState {
  final bool isOwner;
  final bool agreed;
  final bool submitting;
  final bool uncertain;
  final String? error;
  const HandoverConfirmationState({
    this.isOwner = false,
    this.agreed = false,
    this.submitting = false,
    this.uncertain = false,
    this.error,
  });
}

class ContractDetailState {
  final ContractDetailData? data;
  final bool loading;
  final String? error;
  final SettlementView? settlement;
  final bool submitting;
  final bool uncertain;
  final CancellationActionState cancellation;
  final HandoverConfirmationState handover;
  const ContractDetailState({
    this.data,
    this.loading = false,
    this.error,
    this.settlement,
    this.submitting = false,
    this.uncertain = false,
    this.cancellation = const CancellationActionState(),
    this.handover = const HandoverConfirmationState(),
  });

  bool get showHandoverConfirmation {
    final contract = data?.contract;
    if (contract == null) return false;
    return contract.daXacNhanBanGiao == true ||
        (contract.status == 'DANG_THUE' &&
            (contract.daXacNhanBanGiao == null ||
                (contract.pendingHandoverConfirmation &&
                    (handover.isOwner || handover.error != null))));
  }

  ContractDetailState settlementState({
    SettlementView? value,
    bool? loading,
    bool? submitting,
    bool? uncertain,
    String? error,
  }) => ContractDetailState(
    data: data,
    settlement: value ?? settlement,
    loading: loading ?? this.loading,
    submitting: submitting ?? this.submitting,
    uncertain: uncertain ?? this.uncertain,
    error: error,
    cancellation: cancellation,
    handover: handover,
  );

  ContractDetailState withCancellation(CancellationActionState value) =>
      ContractDetailState(
        data: data,
        loading: loading,
        error: error,
        settlement: settlement,
        submitting: submitting,
        uncertain: uncertain,
        cancellation: value,
        handover: handover,
      );

  ContractDetailState withHandover(HandoverConfirmationState value) =>
      ContractDetailState(
        data: data,
        loading: loading,
        error: error,
        settlement: settlement,
        submitting: submitting,
        uncertain: uncertain,
        cancellation: cancellation,
        handover: value,
      );
}

class ContractDetailCubit extends Cubit<ContractDetailState> {
  final String contractId;
  final ContractRepository repository;
  final bool settlementOnly;
  final PaymentRepository? _paymentRepository;
  int _sessionEpoch = 0;
  bool _readAgain = false;
  int _request = 0;
  Future<void>? _inFlight;
  StreamSubscription<void>? _session;
  StreamSubscription<void>? _push;
  ContractDetailCubit({
    required this.contractId,
    required this.repository,
    this.settlementOnly = false,
    PaymentRepository? paymentRepository,
  }) : _paymentRepository = paymentRepository,
       super(const ContractDetailState()) {
    _push = PushService.instance.updates.stream.listen(
      (_) => load(force: true),
    );
    _session = TokenStorage.willChange.listen((_) {
      ++_sessionEpoch;
      ++_request;
      _inFlight = null;
      if (!isClosed) {
        emit(const ContractDetailState(error: 'Phiên đăng nhập đã thay đổi.'));
      }
    });
  }
  @override
  Future<void> close() {
    ++_request;
    _session?.cancel();
    _push?.cancel();
    return super.close();
  }

  Future<void> cancelContract() async {
    await requestCancellation('Không còn nhu cầu nữa');
  }

  Future<List<int>> returnImage(String url) => repository.getHandoverImage(url);

  void agreeToHandover(bool agreed) {
    final action = state.handover;
    if (isClosed ||
        state.loading ||
        action.submitting ||
        action.uncertain ||
        !action.isOwner ||
        state.data?.contract.pendingHandoverConfirmation != true) {
      return;
    }
    emit(
      state.withHandover(
        HandoverConfirmationState(
          isOwner: action.isOwner,
          agreed: agreed,
          error: action.error,
        ),
      ),
    );
  }

  Future<void> confirmHandover() async {
    final action = state.handover;
    if (isClosed ||
        TokenStorage.isChanging ||
        state.loading ||
        state.error != null ||
        action.submitting ||
        action.uncertain ||
        !action.isOwner ||
        !action.agreed ||
        state.data?.contract.pendingHandoverConfirmation != true) {
      return;
    }
    final epoch = _sessionEpoch;
    bool current() =>
        !isClosed && epoch == _sessionEpoch && !TokenStorage.isChanging;
    emit(
      state.withHandover(
        HandoverConfirmationState(
          isOwner: true,
          agreed: true,
          submitting: true,
        ),
      ),
    );
    String? message;
    var uncertain = false;
    var acknowledged = false;
    try {
      final token = await TokenStorage.getToken();
      if (!current()) return;
      if (token == null || token.isEmpty) {
        throw const HandoverConfirmationFailure('Vui lòng đăng nhập lại.');
      }
      await repository.confirmHandover(contractId, sessionToken: token);
      acknowledged = true;
    } catch (error) {
      message =
          error is HandoverConfirmationFailure
              ? customerErrorMessage(error.message)
              : 'Chưa rõ kết quả xác nhận. Vui lòng tải lại hợp đồng để kiểm tra.';
      uncertain = error is! HandoverConfirmationFailure || error.uncertain;
    }
    if (!current()) return;
    emit(
      state.withHandover(
        HandoverConfirmationState(
          isOwner: true,
          submitting: true,
          uncertain: uncertain || acknowledged,
        ),
      ),
    );
    // Only a fresh contract read can establish the result or enable a retry.
    await load(force: true);
    if (!current()) return;
    final confirmed =
        state.error == null &&
        !state.loading &&
        state.data?.contract.daXacNhanBanGiao == true;
    final readSucceeded =
        state.error == null &&
        !state.loading &&
        state.data?.contract.daXacNhanBanGiao != null;
    emit(
      state.withHandover(
        HandoverConfirmationState(
          isOwner: state.handover.isOwner,
          uncertain:
              !confirmed && (acknowledged || (uncertain && !readSucceeded)),
          error:
              confirmed
                  ? null
                  : message ??
                      'Chưa thấy xác nhận trên hợp đồng. Vui lòng tải lại để kiểm tra.',
        ),
      ),
    );
  }

  Future<ContractDetailData?> settlementReviewData() async {
    final epoch = _sessionEpoch;
    final json = await repository.getContractById(contractId);
    if (isClosed ||
        epoch != _sessionEpoch ||
        json['trangThai'] != 'HOAN_THANH') {
      return null;
    }
    return ContractDetailData.fromJson(json, contractId);
  }

  bool _sameCancellationSession(int epoch) =>
      !isClosed && epoch == _sessionEpoch && !TokenStorage.isChanging;

  Future<ContractDetailData> _cancellationSnapshot(
    int epoch, {
    bool reconcile = false,
  }) async {
    var json = await repository.getContractById(contractId);
    if (reconcile) {
      final result = await repository.getCancellation(contractId);
      if (result['doiSoatHuy'] is Map) {
        CancellationReconciliation.fromJson(
          Map<String, dynamic>.from(result['doiSoatHuy'] as Map),
          contractId,
        );
        // Read status after reconciliation evidence, never infer it from a timeout.
        json = await repository.getContractById(contractId);
        json = {
          ...json,
          if (json['doiSoatHuy'] == null) 'doiSoatHuy': result['doiSoatHuy'],
          if (json['hoanTienHuy'] is! List && result['hoanTien'] is List)
            'hoanTienHuy': result['hoanTien'],
        };
      }
    }
    if (!_sameCancellationSession(epoch)) {
      throw const CancellationFailure('Phiên đăng nhập đã thay đổi.');
    }
    final data = ContractDetailData.fromJson(json, contractId);
    ++_request; // Older detail reads cannot overwrite this preflight snapshot.
    emit(
      ContractDetailState(
        data: data,
        settlement: state.settlement,
        cancellation: state.cancellation,
        handover: state.handover,
      ),
    );
    return data;
  }

  Future<bool> prepareCancellation() async {
    if (state.cancellation.busy || isClosed) return false;
    final epoch = _sessionEpoch;
    final previous = state.cancellation;
    Map<String, dynamic>? pending;
    emit(state.withCancellation(const CancellationActionState(busy: true)));
    try {
      final key = await repository.cancellationOperationKey(contractId);
      pending = await repository.pendingCancellationOperation(key);
      final data = await _cancellationSnapshot(
        epoch,
        reconcile: pending != null,
      );
      if (data.contract.status == 'DA_HUY') {
        await repository.rememberCancellationOperation(key, null);
        if (!_sameCancellationSession(epoch)) return false;
        emit(
          state.withCancellation(
            const CancellationActionState(confirmed: true),
          ),
        );
        return true;
      }
      final blocked = data.contract.cancellationBlockedReason;
      if (blocked != null) throw CancellationFailure(blocked);
      emit(
        state.withCancellation(
          CancellationActionState(
            uncertain: pending != null,
            reason: pending?['reason'] as String?,
            error:
                pending == null
                    ? null
                    : 'Có thao tác hủy chưa xác định kết quả. Đối soát hoặc thử lại sẽ giữ nguyên mã thao tác và lý do.',
          ),
        ),
      );
      return true;
    } catch (error) {
      if (_sameCancellationSession(epoch)) {
        emit(
          state.withCancellation(
            CancellationActionState(
              error: customerErrorMessage(error),
              uncertain: pending != null || previous.uncertain,
              reason:
                  pending?['reason'] is String
                      ? pending!['reason'] as String
                      : previous.reason,
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<bool> requestCancellation(String reason) async {
    if (state.cancellation.busy || isClosed) return false;
    final text = reason.trim();
    if (text.isEmpty || text.length > 500) {
      emit(
        state.withCancellation(
          const CancellationActionState(
            error: 'Vui lòng nhập lý do từ 1 đến 500 ký tự.',
          ),
        ),
      );
      return false;
    }
    final epoch = _sessionEpoch;
    final prior = state.cancellation;
    emit(
      state.withCancellation(
        CancellationActionState(
          busy: true,
          uncertain: prior.uncertain,
          reason: prior.reason,
        ),
      ),
    );
    String? key;
    Map<String, dynamic>? marker;
    var posting = false;
    try {
      final sessionToken = await TokenStorage.getToken();
      key = await repository.cancellationOperationKey(contractId);
      marker = await repository.pendingCancellationOperation(key);
      final fresh = await _cancellationSnapshot(
        epoch,
        reconcile: marker != null,
      );
      if (fresh.contract.status == 'DA_HUY') {
        await repository.rememberCancellationOperation(key, null);
        if (!_sameCancellationSession(epoch)) return false;
        emit(
          state.withCancellation(
            const CancellationActionState(confirmed: true),
          ),
        );
        return true;
      }
      final blocked = fresh.contract.cancellationBlockedReason;
      if (blocked != null) throw CancellationFailure(blocked);
      final signed = fresh.contract.status != 'CHO_KY';
      if (marker != null &&
          (marker['reason'] != text || marker['signed'] != signed)) {
        throw const CancellationFailure(
          'Thao tác chưa xác định kết quả phải giữ nguyên lý do và loại hủy. Vui lòng đối soát trước.',
          uncertain: true,
        );
      }
      marker ??= {'id': const Uuid().v4(), 'reason': text, 'signed': signed};
      await repository.rememberCancellationOperation(key, marker);
      if (!_sameCancellationSession(epoch)) return false;
      posting = true;
      CancellationReconciliation? reconciliation;
      if (signed) {
        final response = await repository.requestCancellation(
          contractId,
          text,
          operationId: marker['id'] as String,
          sessionToken: sessionToken,
        );
        if (response['doiSoatHuy'] is Map) {
          reconciliation = CancellationReconciliation.fromJson(
            Map<String, dynamic>.from(response['doiSoatHuy'] as Map),
            contractId,
          );
        }
      } else {
        await repository.cancelContract(contractId);
      }
      if (!_sameCancellationSession(epoch)) return false;
      // This status comes only from the repository's validated backend acknowledgement.
      emit(
        ContractDetailState(
          data: ContractDetailData(
            fresh.contract.copyWith(
              status: 'DA_HUY',
              cancellationReconciliation: reconciliation,
            ),
            fresh.hasPendingDeposit,
            fresh.hasSuccessfulDeposit,
          ),
          cancellation: const CancellationActionState(
            busy: true,
            confirmed: true,
          ),
        ),
      );
      await repository.rememberCancellationOperation(key, null);
      await load(force: true);
      if (!_sameCancellationSession(epoch)) return false;
      emit(
        state.withCancellation(const CancellationActionState(confirmed: true)),
      );
      return true;
    } catch (error) {
      if (!_sameCancellationSession(epoch)) return false;
      final uncertain =
          posting
              ? (error is CancellationFailure && error.uncertain) ||
                  error is! CancellationFailure
              : marker != null || prior.uncertain;
      if (uncertain && marker != null) {
        try {
          final data = await _cancellationSnapshot(epoch, reconcile: true);
          if (data.contract.status == 'DA_HUY') {
            if (key != null) {
              await repository.rememberCancellationOperation(key, null);
            }
            if (!_sameCancellationSession(epoch)) return false;
            emit(
              state.withCancellation(
                const CancellationActionState(confirmed: true),
              ),
            );
            return true;
          }
        } catch (_) {
          // Retain the durable operation and its exact reason while offline.
        }
      } else if (key != null && posting) {
        await repository.rememberCancellationOperation(key, null);
      }
      if (!_sameCancellationSession(epoch)) return false;
      emit(
        state.withCancellation(
          CancellationActionState(
            uncertain: uncertain,
            error: customerErrorMessage(error),
            reason: uncertain ? (marker?['reason'] as String?) : null,
          ),
        ),
      );
      return false;
    }
  }

  Future<void> load({bool force = false}) {
    if (isClosed) return Future.value();
    if (_inFlight != null && (!force || settlementOnly)) {
      if (settlementOnly && force) _readAgain = true;
      return _inFlight!;
    }
    final future = _load();
    _inFlight = future;
    future.then((_) {
      if (identical(_inFlight, future)) _inFlight = null;
      if (_readAgain && !isClosed) {
        _readAgain = false;
        load();
      }
    });
    return future;
  }

  Future<void> _load() async {
    if (isClosed) return;
    if (settlementOnly) return _loadSettlement();
    final request = ++_request;
    emit(
      ContractDetailState(
        data: state.data,
        loading: true,
        cancellation: state.cancellation,
        handover: state.handover,
      ),
    );
    try {
      if (contractId.trim().isEmpty) {
        throw const FormatException('Mã hợp đồng không hợp lệ');
      }
      final json = await repository.getContractById(contractId);
      if (isClosed || request != _request) return;
      if (state.cancellation.confirmed && json['trangThai'] != 'DA_HUY') {
        throw const FormatException(
          'Backend đã xác nhận hủy; dữ liệu tải lại chưa đồng bộ. Vui lòng tải lại hợp đồng.',
        );
      }
      SettlementView? settlement;
      if (json['quyetToan'] is Map) {
        try {
          settlement = SettlementView.fromJson(
            Map<String, dynamic>.from(json['quyetToan'] as Map),
            contractId,
          );
        } on FormatException {
          /* Optional statement cannot hide the signed contract. */
        }
      }
      final data = ContractDetailData.fromJson(json, contractId);
      var isOwner = false;
      String? handoverError;
      if (data.contract.pendingHandoverConfirmation &&
          data.contract.customerId?.isNotEmpty == true) {
        try {
          isOwner = await repository.isCurrentCustomer(
            data.contract.customerId!,
          );
        } catch (_) {
          handoverError =
              'Không thể kiểm tra quyền xác nhận. Vui lòng tải lại hợp đồng.';
        }
      }
      if (isClosed || request != _request) return;
      emit(
        ContractDetailState(
          data: data,
          settlement: settlement,
          cancellation: state.cancellation,
          handover: HandoverConfirmationState(
            isOwner: isOwner,
            submitting: state.handover.submitting,
            uncertain:
                data.contract.daXacNhanBanGiao == null &&
                state.handover.uncertain,
            error: handoverError,
          ),
        ),
      );
    } catch (error) {
      if (isClosed || request != _request) return;
      emit(
        ContractDetailState(
          data: state.data,
          cancellation: state.cancellation,
          handover: state.handover,
          error: customerErrorMessage(error),
        ),
      );
    }
  }

  Future<void> _loadSettlement() async {
    final request = ++_request;
    emit(state.settlementState(loading: true));
    try {
      var value = await repository.getSettlement(contractId);
      if (isClosed || request != _request) return;
      var uncertain = false;
      final pending = await repository.pendingSettlementOperation(contractId);
      if (pending != null) {
        uncertain = true;
        final result = await repository.reconcileSettlementOperation(
          contractId,
          pending['id'] as String,
          pending['kind'] as String,
        );
        if (result['daGhiNhan'] == true) {
          // The operation read waits for the writer's lock; re-read AFTER that
          // evidence rather than publishing a financial snapshot read before it.
          value = await repository.getSettlement(contractId);
        }
        if (result['daGhiNhan'] == true && pending['phase'] != 'link') {
          await repository.rememberSettlementOperation(contractId, null);
          uncertain = false;
        } else if (result['daGhiNhan'] == true &&
            pending['phase'] == 'link' &&
            result['maThanhToan'] is String) {
          final payment = await (_paymentRepository ?? PaymentRepository())
              .getPaymentById(result['maThanhToan'] as String);
          // A persisted link or terminal result proves the previous link request outcome.
          if (payment.maHopDong == contractId &&
              (payment.duongDanThanhToan != null ||
                  payment.trangThai != 'CHO_THANH_TOAN')) {
            await repository.rememberSettlementOperation(contractId, null);
            uncertain = false;
          }
        }
      }
      if (isClosed || request != _request) return;
      emit(
        state.settlementState(
          value: value,
          loading: false,
          uncertain: uncertain,
        ),
      );
    } catch (error) {
      if (isClosed || request != _request) return;
      emit(
        state.settlementState(
          loading: false,
          error: customerErrorMessage(error),
        ),
      );
    }
  }

  Future<void> settlementFeedback(
    String type, {
    String? paymentId,
    String? reason,
    String? feedbackId,
    String? expectedHash,
    num? expectedAmount,
    String? replySeenAt,
  }) async {
    final snapshot = state.settlement;
    if (snapshot == null ||
        snapshot.hash == null ||
        state.submitting ||
        state.uncertain) {
      return;
    }
    if (expectedHash != snapshot.hash) {
      emit(
        state.settlementState(error: 'Quyết toán đã thay đổi. Hãy xem lại.'),
      );
      return;
    }
    final epoch = _sessionEpoch;
    emit(state.settlementState(submitting: true));
    String? error;
    var uncertain = false;
    final operation = const Uuid().v4();
    try {
      await repository.rememberSettlementOperation(contractId, {
        'id': operation,
        'kind': 'QT_KHACH',
      });
      if (isClosed || epoch != _sessionEpoch) return;
      await repository.sendSettlementFeedback(
        contractId,
        hash: snapshot.hash!,
        operationId: operation,
        type: type,
        paymentId: paymentId,
        reason: reason,
        feedbackId: feedbackId,
        expectedAmount: expectedAmount,
        replySeenAt: replySeenAt,
      );
      await repository.rememberSettlementOperation(contractId, null);
    } catch (failure) {
      error = customerErrorMessage(failure);
      uncertain = failure is SettlementFailure && failure.uncertain;
      if (!uncertain) {
        await repository.rememberSettlementOperation(contractId, null);
      }
    }
    if (isClosed || epoch != _sessionEpoch) return;
    emit(state.settlementState(uncertain: uncertain));
    await load(force: true);
    if (!isClosed && epoch == _sessionEpoch) {
      emit(
        state.settlementState(
          submitting: false,
          uncertain: state.uncertain,
          error: uncertain && !state.uncertain ? null : error,
        ),
      );
    }
  }

  Future<String?> settlementPayment() async {
    final snapshot = state.settlement;
    if (snapshot == null ||
        snapshot.hash == null ||
        !snapshot.allows('thanhToan') ||
        state.submitting ||
        state.uncertain) {
      return null;
    }
    final epoch = _sessionEpoch;
    emit(state.settlementState(submitting: true));
    String? url;
    String? error;
    var uncertain = false;
    final operation = const Uuid().v4();
    try {
      await repository.rememberSettlementOperation(contractId, {
        'id': operation,
        'kind': 'QT_THU',
      });
      if (isClosed || epoch != _sessionEpoch) return null;
      final id = await repository.createSettlementCollection(
        contractId,
        hash: snapshot.hash!,
        operationId: operation,
      );
      if (epoch != _sessionEpoch || isClosed) return null;
      // Reuse PAY-02: a failed link request is never automatically repeated.
      await repository.rememberSettlementOperation(contractId, {
        'id': operation,
        'kind': 'QT_THU',
        'phase': 'link',
      });
      if (isClosed || epoch != _sessionEpoch) return null;
      final payment = await (_paymentRepository ?? PaymentRepository())
          .createVnpayPaymentUrl(id);
      url = payment.duongDanThanhToan;
      await repository.rememberSettlementOperation(contractId, null);
    } catch (failure) {
      error = '$failure';
      uncertain = true;
    }
    if (isClosed || epoch != _sessionEpoch) return null;
    emit(state.settlementState(uncertain: uncertain));
    await load(force: true);
    if (isClosed || epoch != _sessionEpoch) return null;
    emit(
      state.settlementState(
        submitting: false,
        uncertain: uncertain && state.uncertain,
        error: uncertain && !state.uncertain ? null : error,
      ),
    );
    return url;
  }
}
