import 'package:rentcam/core/network/customer_error_message.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'dart:async';
import '../../../core/storage/token_storage.dart';
import '../../../core/formatters/rental_time_formatter.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'rental_event.dart';
import 'rental_state.dart';
import '../../device_detail/data/device_detail_repository.dart';
import '../../identity_verification/data/identity_verification_repository.dart';
import '../../cart/data/repositories/dio_cart_repository.dart';
import '../../../domain/entities/device_detail.dart';
import '../../cart/domain/models/cart_item_model.dart';
import '../domain/rental_quote.dart';
import '../../branches/domain/branch_working_hours.dart';

export 'rental_event.dart';
export 'rental_state.dart';

class _ValidateHeldReturnTime extends RentalEvent {
  final Completer<bool> result;
  const _ValidateHeldReturnTime(this.result);
}

class RentalBloc extends Bloc<RentalEvent, RentalState> {
  int _sessionGeneration = 0;
  int _availabilityGeneration = 0;
  int _holdGeneration = 0;
  bool _editingHold = false;
  UpdateCartHold? _queuedHoldEdit;

  Future<RentalIdentityCheck> checkRentalIdentity() =>
      _identityRepository.checkRentalIdentity();

  Future<bool> validateHeldReturnTime() {
    if (isClosed) return Future.value(false);
    final result = Completer<bool>();
    add(_ValidateHeldReturnTime(result));
    return result.future;
  }

  Future<bool> _validateHeldReturnTime(Emitter<RentalState> emit) async {
    final before = state;
    if (isClosed ||
        before.maGiuCho == null ||
        !before.isValidToRent ||
        before.isCreatingReservation ||
        before.isCreatingContract) {
      return false;
    }
    final session = _sessionGeneration;
    final revision = _availabilityGeneration;
    final hold = _holdGeneration;
    bool current() =>
        !isClosed &&
        !emit.isDone &&
        session == _sessionGeneration &&
        revision == _availabilityGeneration &&
        hold == _holdGeneration &&
        state.maGiuCho == before.maGiuCho;
    emit(before.copyWith(isChecking: true));
    try {
      final identity = await checkRentalIdentity();
      if (!current()) return false;
      if (!identity.isEligible) {
        emit(state.copyWith(isChecking: false, identityCheck: identity));
        return false;
      }
      await _repository.validateExpectedReturnTime(
        before.branchId!,
        before.returnDate!,
        pickupDate: before.pickupDate!,
      );
      if (!current()) return false;
      final actual = await _repository.getReservationStatus(before.maGiuCho!);
      if (!current()) return false;
      _acceptCartSnapshot(actual, before, emit);
      return actual['trangThai'] == 'DANG_GIU' &&
          state.isValidToRent &&
          state.isCriteriaMatchingReservation &&
          (state.initialTimeRemaining ?? Duration.zero) >
              reservationStopwatch.elapsed;
    } catch (error) {
      if (current()) {
        emit(
          state.copyWith(
            isChecking: false,
            reservationError:
                error is BranchWorkingHoursFailure
                    ? error.message
                    : error is IdentityRequestFailure
                    ? error.message
                    : 'Không thể kiểm tra lượt giữ chỗ và giờ hoạt động của cửa hàng. Vui lòng thử lại.',
          ),
        );
      }
      return false;
    }
  }

  Future<List<BranchAvailability>> eligibleBranches() async {
    final before = state;
    final session = _sessionGeneration;
    final revision = _availabilityGeneration;
    final error = RentalTimeFormatter.periodError(
      before.pickupDate,
      before.returnDate,
    );
    if (error != null) throw StateError(error);
    final quantities = <String, int>{};
    if (before.cartItems.isEmpty) {
      if (before.selectedDevice == null) return [];
      quantities[before.selectedDevice!.id] = before.quantity;
    } else {
      for (final line in before.cartItems) {
        quantities.update(
          line.modelId,
          (n) => n + line.quantity,
          ifAbsent: () => line.quantity,
        );
      }
    }
    final eligible = <BranchAvailability>[];
    for (final branch
        in before.selectedDevice?.branches ?? <BranchAvailability>[]) {
      var valid =
          before.maGiuCho != null &&
          before.isCriteriaMatchingReservation &&
          !before.isReservationExpired &&
          branch.branchId == before.branchId;
      if (!valid) {
        valid = true;
        for (final entry in quantities.entries) {
          final count = await _repository.checkAvailability(
            branch.branchId,
            entry.key,
            before.pickupDate!,
            before.returnDate!,
          );
          if (count < entry.value) {
            valid = false;
            break;
          }
        }
      }
      if (valid) eligible.add(branch);
    }
    if (isClosed ||
        session != _sessionGeneration ||
        revision != _availabilityGeneration ||
        state.maGiuCho != before.maGiuCho ||
        state.contractId != before.contractId ||
        state.branchId != before.branchId ||
        state.pickupDate != before.pickupDate ||
        state.returnDate != before.returnDate ||
        state.quantity != before.quantity) {
      throw StateError(
        'Thông tin thuê đã thay đổi. Hãy mở lại danh sách chi nhánh.',
      );
    }
    return eligible;
  }

  StreamSubscription<void>? _session;
  @override
  Future<void> close() {
    ++_sessionGeneration;
    _session?.cancel();
    return super.close();
  }

  final DeviceDetailRepository _repository;
  final IdentityVerificationRepository _identityRepository;
  final Stopwatch reservationStopwatch = Stopwatch();
  final DioCartRepository _cartRepository;

  RentalBloc({
    DeviceDetailRepository? repository,
    IdentityVerificationRepository? identityRepository,
    DioCartRepository? cartRepository,
  }) : _repository = repository ?? DeviceDetailRepository(),
       _identityRepository =
           identityRepository ?? IdentityVerificationRepository(),
       _cartRepository = cartRepository ?? DioCartRepository(),
       super(const RentalState()) {
    on<_ValidateHeldReturnTime>((event, emit) async {
      var valid = false;
      try {
        valid = await _validateHeldReturnTime(emit);
      } finally {
        event.result.complete(valid);
      }
    });
    _session = TokenStorage.changes.listen((_) {
      _cartRepository.invalidateSession();
      ++_sessionGeneration;
      add(const ClearRentalState());
    });
    on<AdoptCartCheckout>((event, emit) async {
      final generation = _sessionGeneration;
      if (event.items.isEmpty ||
          state.isCreatingReservation ||
          state.isCreatingContract ||
          state.contractPriceReview != null ||
          state.isChecking) {
        return;
      }
      emit(const RentalState(isCreatingReservation: true));
      try {
        final rows = event.hold['cartItems'];
        final items =
            rows is List
                ? rows
                    .map(
                      (row) => DioCartRepository.fromJson(
                        Map<String, dynamic>.from(row as Map),
                      ),
                    )
                    .toList()
                : event.items;
        final device = await _repository.getDeviceDetail(items.first.modelId);
        if (isClosed || generation != _sessionGeneration) return;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'persistedMaGiuCho',
          event.hold['maGiuCho'] as String,
        );
        if (isClosed || generation != _sessionGeneration) return;
        reservationStopwatch
          ..reset()
          ..start();
        emit(_cartSnapshot(event.hold, items, device));
      } catch (e) {
        if (isClosed || generation != _sessionGeneration) return;
        emit(RentalState(reservationError: customerErrorMessage(e)));
      }
    });
    on<InitializeRental>(_onInitializeRental);
    on<UpdateCartHold>(_onUpdateCartHold);
    on<ReconcileCartHold>((event, emit) async {
      if (state.isChecking ||
          state.isCreatingContract ||
          state.contractPriceReview != null ||
          state.cartItems.isEmpty) {
        return;
      }
      final before = state;
      emit(state.copyWith(isChecking: true));
      await _reconcileCartHold(before, emit);
    });
    on<UpdateRentalPeriod>(_onUpdateRentalPeriod);
    on<UpdateRentalBranch>(_onUpdateRentalBranch);
    on<ToggleConfirmation>(_onToggleConfirmation);
    on<UpdateQuantity>(_onUpdateQuantity);
    on<FetchAvailabilityAndQuote>(_onFetchAvailabilityAndQuote);
    on<CreateContract>(_onCreateContract);
    on<AcknowledgeContractPrice>((event, emit) {
      final review = state.contractPriceReview;
      if (review?.verified != true || state.isCreatingContract) return;
      emit(
        state.copyWith(
          contractId: review!.contractId,
          clearContractPriceReview: true,
          createContractError: null,
        ),
      );
    });
    on<RetryContractPriceCheck>((event, emit) async {
      final review = state.contractPriceReview;
      if (review == null || state.isCreatingContract) return;
      final before = state;
      emit(state.copyWith(isCreatingContract: true));
      await _acceptCreatedContract(review.contractId, const {}, before, emit);
    });
    on<CreateReservation>(_onCreateReservation);
    on<CancelReservation>(_onCancelReservation);
    on<CheckReservationStatus>(_onCheckReservationStatus);
    on<FetchActiveReservation>(_onFetchActiveReservation);
    on<ClearRentalState>(_onClearRentalState);
    on<ClearRentalSession>(_onClearRentalSession);
    on<LoadCustomerProfile>(_onLoadCustomerProfile);
  }

  RentalState _cartSnapshot(
    Map<String, dynamic> hold,
    List<CartItemModel> items,
    DeviceDetail device,
  ) {
    if (hold['trangThai'] != 'DANG_GIU' ||
        items.isEmpty ||
        RentalTimeFormatter.instant(hold['hetHanLuc'] as String).difference(
              RentalTimeFormatter.instant(hold['thoiGianServer'] as String),
            ) <=
            Duration.zero) {
      throw const FormatException(
        'Giữ chỗ không còn hiệu lực. Hãy kiểm tra lại.',
      );
    }
    final quotes = (hold['baoGia'] as List).cast<Map<String, dynamic>>();
    final quantity = items.fold<int>(0, (sum, item) => sum + item.quantity);
    final quote = <String, dynamic>{
      'baoGia': [
        for (final line in quotes) Map<String, dynamic>.unmodifiable(line),
      ],
      'soNgayTinhPhi': items.first.rentalDays,
      if (hold.containsKey('khuyenMai')) 'khuyenMai': hold['khuyenMai'],
    };
    final pricing = RentalPricing.fromJson(quote, quantity: quantity);
    if (quotes.length != items.length ||
        pricing.lines.fold<int>(0, (sum, line) => sum + line.quantity) !=
            quantity) {
      throw const FormatException('Báo giá không khớp lựa chọn giữ chỗ.');
    }
    return RentalState(
      selectedDevice: device,
      cartItems: items,
      branchId: items.first.branchId,
      pickupDate: items.first.startDate,
      returnDate: items.first.endDate,
      quantity: quantity,
      availableQuantity: quantity,
      priceQuote: quote,
      checkError: pricing.validationError,
      maGiuCho: hold['maGiuCho'] as String,
      initialTimeRemaining: RentalTimeFormatter.instant(
        hold['hetHanLuc'] as String,
      ).difference(
        RentalTimeFormatter.instant(hold['thoiGianServer'] as String),
      ),
      reservationServerTime: RentalTimeFormatter.instant(
        hold['thoiGianServer'] as String,
      ),
      daXacNhanThongTin: hold['daXacNhanThongTin'] == true,
      reservedBranchId: items.first.branchId,
      reservedPickupDate: items.first.startDate,
      reservedReturnDate: items.first.endDate,
      reservedQuantity: quantity,
    );
  }

  Duration _syncReservationClock(Map<String, dynamic> actual) {
    final remaining = RentalTimeFormatter.instant(
      actual['hetHanLuc'] as String,
    ).difference(
      RentalTimeFormatter.instant(actual['thoiGianServer'] as String),
    );
    reservationStopwatch
      ..reset()
      ..start();
    return remaining;
  }

  void _acceptCartSnapshot(
    Map<String, dynamic> actual,
    RentalState before,
    Emitter<RentalState> emit, {
    String? notice,
  }) {
    if (actual['maGiuCho'] != before.maGiuCho) {
      throw const FormatException('Sai lượt giữ chỗ');
    }
    if (actual['trangThai'] != 'DANG_GIU') {
      emit(
        before.copyWith(
          isChecking: false,
          isReservationExpired: [
            'HET_HAN',
            'DA_HUY',
          ].contains(actual['trangThai']),
          cartEditNeedsReconciliation:
              actual['trangThai'] == 'DA_CHUYEN_HOP_DONG',
          cartEditError:
              'Giữ chỗ không còn được chỉnh sửa. Hãy kiểm tra lại trạng thái thuê.',
        ),
      );
      return;
    }
    if (actual['baoGia'] is! List || actual['cartItems'] is! List) {
      emit(
        before.copyWith(
          isChecking: false,
          isSyncingReservation: false,
          checkError:
              'Giữ chỗ chưa có đủ báo giá để kiểm tra. Vui lòng tải lại trước khi tiếp tục.',
          isConfirmed: false,
        ),
      );
      return;
    }
    final items =
        (actual['cartItems'] as List)
            .map(
              (row) => DioCartRepository.fromJson(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList();
    if (items.isEmpty) throw const FormatException('Thiếu lựa chọn giữ chỗ');
    final snapshot = _cartSnapshot(actual, items, before.selectedDevice!);
    final priceChanged =
        before.priceQuote != null &&
        (before.rentalAfterDiscount != snapshot.rentalAfterDiscount ||
            before.deposit != snapshot.deposit);
    final remaining = _syncReservationClock(actual);
    emit(
      snapshot.copyWith(
        // Re-anchor to the server deadline, including a committed edit found by GET.
        initialTimeRemaining: remaining,
        isChecking: _editingHold && _queuedHoldEdit != null,
        customerProfile: state.customerProfile,
        isConfirmed:
            !priceChanged &&
            before.isConfirmed &&
            snapshot.branchId == before.branchId &&
            snapshot.pickupDate == before.pickupDate &&
            snapshot.returnDate == before.returnDate &&
            snapshot.quantity == before.quantity,
        cartEditError:
            notice ??
            (priceChanged
                ? 'Báo giá đã thay đổi. Vui lòng kiểm tra lại giá thuê, tiền cọc và tổng tiền.'
                : null),
      ),
    );
  }

  Future<void> _reconcileCartHold(
    RentalState before,
    Emitter<RentalState> emit, {
    String? notice,
  }) async {
    final generation = _sessionGeneration;
    final read = ++_holdGeneration;
    try {
      final actual = await _cartRepository.getHeldCart(before.maGiuCho!);
      if (isClosed ||
          generation != _sessionGeneration ||
          read != _holdGeneration ||
          state.maGiuCho != before.maGiuCho) {
        return;
      }
      _acceptCartSnapshot(actual, before, emit, notice: notice);
    } catch (_) {
      if (isClosed ||
          generation != _sessionGeneration ||
          read != _holdGeneration ||
          state.maGiuCho != before.maGiuCho) {
        return;
      }
      emit(
        before.copyWith(
          isChecking: false,
          cartEditNeedsReconciliation: true,
          cartEditError:
              'Chưa xác định kết quả. Kiểm tra lại giữ chỗ trước khi tiếp tục; ứng dụng không tự gửi lại.',
        ),
      );
    }
  }

  Future<void> _onUpdateCartHold(
    UpdateCartHold event,
    Emitter<RentalState> emit,
  ) async {
    if (state.contractPriceReview != null) return;
    if (_editingHold) {
      _queuedHoldEdit = event;
      return;
    }
    if (state.cartItems.isEmpty ||
        state.maGiuCho == null ||
        state.isChecking ||
        state.isCreatingContract ||
        state.isReservationExpired ||
        state.contractId != null) {
      return;
    }
    final periodError = RentalTimeFormatter.periodError(
      event.pickup,
      event.dropoff,
    );
    if (periodError != null) {
      emit(state.copyWith(cartEditError: periodError, isConfirmed: false));
      return;
    }
    _editingHold = true;
    ++_holdGeneration;
    ++_availabilityGeneration;
    try {
      var next = event;
      while (true) {
        await _applyHoldEdit(next, emit);
        final queued = _queuedHoldEdit;
        _queuedHoldEdit = null;
        if (queued == null ||
            isClosed ||
            state.cartEditNeedsReconciliation ||
            state.maGiuCho == null ||
            state.isReservationExpired ||
            state.contractId != null) {
          break;
        }
        final invalid = RentalTimeFormatter.periodError(
          queued.pickup,
          queued.dropoff,
        );
        if (invalid != null) {
          emit(
            state.copyWith(
              isChecking: false,
              cartEditError: invalid,
              isConfirmed: false,
            ),
          );
          break;
        }
        ++_holdGeneration;
        ++_availabilityGeneration;
        next = queued;
      }
    } finally {
      _editingHold = false;
      _queuedHoldEdit = null;
    }
  }

  Future<void> _applyHoldEdit(
    UpdateCartHold event,
    Emitter<RentalState> emit,
  ) async {
    final before = state;
    final generation = _sessionGeneration;
    emit(state.copyWith(isChecking: true, isConfirmed: false));
    if (before.cartEditNeedsReconciliation) {
      await _reconcileCartHold(before, emit);
      return;
    }
    try {
      final actual = await _cartRepository.updateHeldCart(
        before.maGiuCho!,
        before.cartItems,
        branchId: event.branchId,
        pickup: event.pickup,
        dropoff: event.dropoff,
      );
      if (isClosed ||
          generation != _sessionGeneration ||
          state.maGiuCho != before.maGiuCho) {
        return;
      }
      _acceptCartSnapshot(actual, before, emit);
    } catch (error) {
      if (isClosed ||
          generation != _sessionGeneration ||
          state.maGiuCho != before.maGiuCho) {
        return;
      }
      if (error is BranchWorkingHoursFailure) {
        emit(before.copyWith(isChecking: false, cartEditError: error.message));
        return;
      }
      if (error is CartHoldEditFailure &&
          !error.uncertain &&
          ['INSUFFICIENT_DEVICES', 'BRANCH_NOT_FOUND'].contains(error.code)) {
        emit(before.copyWith(isChecking: false, cartEditError: error.message));
      } else {
        // PUT is never retried. GET the same hold, including its actual versions and quotes.
        await _reconcileCartHold(
          before,
          emit,
          notice:
              error is CartHoldEditFailure && error.uncertain
                  ? 'Đã kiểm tra lại giữ chỗ. Hãy xác nhận thông tin thực tế đang hiển thị trước khi tiếp tục.'
                  : customerErrorMessage(error),
        );
      }
    }
  }

  Future<void> _onLoadCustomerProfile(
    LoadCustomerProfile event,
    Emitter<RentalState> emit,
  ) async {
    final session = _sessionGeneration;
    emit(state.copyWith(isLoadingProfile: true, profileError: null));
    try {
      final profile = await _identityRepository.getCustomerProfile();
      if (isClosed || session != _sessionGeneration) return;
      emit(
        state.copyWith(
          isLoadingProfile: false,
          customerProfile: profile,
          daXacNhanThongTin: profile.daXacNhanThongTin,
        ),
      );
    } catch (e) {
      if (isClosed || session != _sessionGeneration) return;
      emit(
        state.copyWith(
          isLoadingProfile: false,
          profileError: customerErrorMessage(e),
        ),
      );
    }
  }

  void _onClearRentalState(ClearRentalState event, Emitter<RentalState> emit) {
    ++_sessionGeneration;
    ++_availabilityGeneration;
    reservationStopwatch.stop();
    reservationStopwatch.reset();
    emit(const RentalState());
  }

  Future<void> _onClearRentalSession(
    ClearRentalSession event,
    Emitter<RentalState> emit,
  ) async {
    ++_sessionGeneration;
    ++_availabilityGeneration;
    reservationStopwatch.stop();
    reservationStopwatch.reset();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('persistedMaGiuCho');
    emit(state.copyWith(clearReservation: true, clearContract: true));
  }

  void _onToggleConfirmation(
    ToggleConfirmation event,
    Emitter<RentalState> emit,
  ) {
    emit(state.copyWith(isConfirmed: event.isConfirmed));
  }

  void _onInitializeRental(InitializeRental event, Emitter<RentalState> emit) {
    if ((state.maGiuCho != null && state.contractId == null) ||
        state.isCreatingReservation ||
        state.isCreatingContract) {
      return;
    }
    if (state.contractId != null ||
        state.selectedDevice?.id != event.device.id) {
      ++_availabilityGeneration;
      ++_sessionGeneration;
      emit(
        RentalState(
          selectedDevice: event.device,
          pickupDate: null,
          returnDate: null,
          quantity: 1,
          branchId: null,
          isConfirmed: false,
        ),
      );
    } else {
      final invalidBranch =
          state.branchId != null &&
          !event.device.branches.any(
            (branch) => branch.branchId == state.branchId,
          );
      if (invalidBranch) {
        ++_availabilityGeneration;
      }
      emit(
        state.copyWith(
          selectedDevice: event.device,
          clearBranch: invalidBranch,
          clearAvailability: invalidBranch,
          isChecking: invalidBranch ? false : state.isChecking,
        ),
      );
    }
  }

  void _onUpdateRentalPeriod(
    UpdateRentalPeriod event,
    Emitter<RentalState> emit,
  ) {
    if (state.isCreatingReservation ||
        state.isCreatingContract ||
        state.contractPriceReview != null) {
      return;
    }
    ++_availabilityGeneration;
    DateTime newPickup = event.pickupDate;
    DateTime newReturn =
        event.returnDate ??
        state.returnDate ??
        newPickup.add(const Duration(days: 1));

    if (event.returnDate == null) {
      if (newReturn.isBefore(newPickup) ||
          newReturn.isAtSameMomentAs(newPickup)) {
        newReturn = newPickup.add(const Duration(days: 1));
      }
    }

    if (state.maGiuCho != null && state.cartItems.isNotEmpty) {
      add(
        UpdateCartHold(
          branchId: state.branchId!,
          pickup: newPickup,
          dropoff: newReturn,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        pickupDate: newPickup,
        returnDate: newReturn,
        isReservationExpired: false,
        clearAvailability: true,
      ),
    );
    add(const FetchAvailabilityAndQuote());
  }

  void _onUpdateRentalBranch(
    UpdateRentalBranch event,
    Emitter<RentalState> emit,
  ) {
    if (state.isCreatingReservation ||
        state.isCreatingContract ||
        state.contractPriceReview != null) {
      return;
    }
    if (state.selectedDevice == null ||
        !state.selectedDevice!.branches.any(
          (branch) => branch.branchId == event.branchId,
        )) {
      return;
    }
    ++_availabilityGeneration;
    if (state.maGiuCho != null && state.cartItems.isNotEmpty) {
      add(
        UpdateCartHold(
          branchId: event.branchId,
          pickup: state.pickupDate!,
          dropoff: state.returnDate!,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        branchId: event.branchId,
        clearAvailability: true,
        isReservationExpired: false,
      ),
    );
    add(const FetchAvailabilityAndQuote());
  }

  void _onUpdateQuantity(UpdateQuantity event, Emitter<RentalState> emit) {
    if (state.isCreatingReservation ||
        state.isCreatingContract ||
        state.contractPriceReview != null) {
      return;
    }
    if (state.maGiuCho != null) {
      emit(
        state.copyWith(
          checkError:
              'Giữ chỗ có số lượng cố định. Hủy lượt cũ trước khi chọn lại.',
        ),
      );
      return;
    }
    ++_availabilityGeneration;
    if (event.quantity < 1) return;
    emit(
      state.copyWith(
        quantity: event.quantity,
        clearAvailability: true,
        isReservationExpired: false,
      ),
    );
    add(const FetchAvailabilityAndQuote());
  }

  Future<void> _onFetchAvailabilityAndQuote(
    FetchAvailabilityAndQuote event,
    Emitter<RentalState> emit,
  ) async {
    final before = state;
    if (before.selectedDevice == null ||
        before.branchId == null ||
        before.pickupDate == null ||
        before.returnDate == null ||
        before.isCreatingReservation ||
        before.isCreatingContract) {
      return;
    }
    if (state.contractPriceReview != null) return;
    if (before.maGiuCho != null) {
      if (_editingHold) return;
      emit(before.copyWith(isChecking: true));
      // Fixed Schema33 selection sets are edited through UpdateCartHold.
      await _reconcileCartHold(before, emit);
      return;
    }
    final session = _sessionGeneration;
    final request = ++_availabilityGeneration;
    bool current() =>
        !isClosed &&
        !emit.isDone &&
        session == _sessionGeneration &&
        request == _availabilityGeneration;
    emit(
      before.copyWith(
        isChecking: true,
        clearAvailability: true,
        showInsufficientDeviceDialog: false,
        showBranchNotFoundDialog: false,
      ),
    );
    try {
      final available = await _repository.checkAvailability(
        before.branchId!,
        before.selectedDevice!.id,
        before.pickupDate!,
        before.returnDate!,
      );
      if (!current()) return;
      final quote = await _repository.getPriceQuote(
        before.branchId!,
        before.selectedDevice!.id,
        before.quantity,
        before.pickupDate!,
        before.returnDate!,
      );
      if (!current()) return;
      emit(
        state.copyWith(
          isChecking: false,
          availableQuantity: available,
          priceQuote: quote,
          checkError:
              RentalPricing.fromJson(
                quote,
                quantity: before.quantity,
              ).validationError,
        ),
      );
    } catch (error) {
      if (!current()) return;
      emit(
        state.copyWith(
          isChecking: false,
          checkError: customerErrorMessage(error),
        ),
      );
    }
  }

  Future<void> _onCreateReservation(
    CreateReservation event,
    Emitter<RentalState> emit,
  ) async {
    if (!state.isValidToRent ||
        state.isCreatingReservation ||
        state.isCreatingContract ||
        state.maGiuCho != null) {
      return;
    }
    final before = state;
    final session = _sessionGeneration;
    final key = before.idempotencyKey ?? const Uuid().v4();
    emit(state.copyWith(isCreatingReservation: true, idempotencyKey: key));
    try {
      final identity = await checkRentalIdentity();
      if (isClosed || session != _sessionGeneration) return;
      if (!identity.isEligible) {
        emit(
          state.copyWith(isCreatingReservation: false, identityCheck: identity),
        );
        return;
      }
      final result = await _repository.createReservation(
        maCuaHang: before.branchId!,
        maDongMay: before.selectedDevice!.id,
        soLuong: before.quantity,
        ngayBatDau: before.pickupDate!,
        ngayKetThuc: before.returnDate!,
        idempotencyKey: key,
      );
      if (isClosed || session != _sessionGeneration) return;
      final id = result['maGiuCho'] as String;
      final prefs = await SharedPreferences.getInstance();
      if (isClosed || session != _sessionGeneration) return;
      await prefs.setString('persistedMaGiuCho', id);
      final actual = await _repository.getReservationStatus(id);
      if (isClosed || session != _sessionGeneration) return;
      if (actual['maGiuCho'] != id) {
        throw const FormatException('Sai lượt giữ chỗ.');
      }
      if (actual['trangThai'] == 'DA_CHUYEN_HOP_DONG') {
        final contractId = await _repository.getContractIdByHold(id);
        if (isClosed || session != _sessionGeneration) return;
        if (contractId == null) {
          throw const FormatException('Chưa tải được hợp đồng.');
        }
        await prefs.remove('persistedMaGiuCho');
        await _acceptCreatedContract(contractId, const {}, before, emit);
        return;
      }
      final items =
          (actual['cartItems'] as List)
              .map(
                (row) => DioCartRepository.fromJson(
                  Map<String, dynamic>.from(row as Map),
                ),
              )
              .toList();
      final snapshot = _cartSnapshot(actual, items, before.selectedDevice!);
      reservationStopwatch
        ..reset()
        ..start();
      emit(
        snapshot.copyWith(
          idempotencyKey: key,
          customerProfile: state.customerProfile,
        ),
      );
    } catch (error) {
      if (isClosed || session != _sessionGeneration) return;
      emit(
        state.copyWith(
          isCreatingReservation: false,
          reservationError: customerErrorMessage(error),
        ),
      );
    }
  }

  Future<void> _onCancelReservation(
    CancelReservation event,
    Emitter<RentalState> emit,
  ) async {
    if (state.contractPriceReview != null ||
        state.maGiuCho == null ||
        _editingHold ||
        state.isChecking ||
        state.isCreatingContract ||
        state.isCreatingReservation) {
      return;
    }
    final before = state;
    final session = _sessionGeneration;
    // In-flight reads of this hold must not restore it after cancellation.
    ++_holdGeneration;
    ++_availabilityGeneration;
    emit(state.copyWith(isChecking: true));
    try {
      await _repository.cancelReservation(before.maGiuCho!);
    } catch (error) {
      if (isClosed || session != _sessionGeneration) return;
      try {
        final actual = await _repository.getReservationStatus(before.maGiuCho!);
        if (isClosed || session != _sessionGeneration) return;
        if (!['DA_HUY', 'HET_HAN'].contains(actual['trangThai'])) {
          emit(
            before.copyWith(
              isChecking: false,
              reservationError:
                  'Chưa xác nhận hủy giữ chỗ. Hãy kiểm tra lại trước khi tiếp tục.',
            ),
          );
          return;
        }
      } catch (_) {
        if (isClosed || session != _sessionGeneration) return;
        emit(
          before.copyWith(
            isChecking: false,
            reservationError: customerErrorMessage(error),
          ),
        );
        return;
      }
    }
    if (isClosed || session != _sessionGeneration) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('persistedMaGiuCho');
    if (isClosed || session != _sessionGeneration) return;
    reservationStopwatch
      ..stop()
      ..reset();
    final canRecheck =
        state.selectedDevice != null &&
        state.branchId != null &&
        state.pickupDate != null &&
        state.returnDate != null &&
        // A mixed cart cannot be repriced as one model with its total quantity.
        before.cartItems.every(
          (item) => item.modelId == state.selectedDevice!.id,
        );
    emit(
      state.copyWith(
        isChecking: canRecheck,
        clearReservation: true,
        clearAvailability: true,
      ),
    );
    if (canRecheck) add(const FetchAvailabilityAndQuote());
  }

  Future<void> _onCheckReservationStatus(
    CheckReservationStatus event,
    Emitter<RentalState> emit,
  ) async {
    if (state.maGiuCho == null ||
        _editingHold ||
        state.isCreatingContract ||
        state.contractPriceReview != null) {
      return;
    }
    final session = _sessionGeneration;
    final holdRevision = _holdGeneration;
    final holdId = state.maGiuCho!;
    try {
      final status = await _repository.getReservationStatus(holdId);
      if (isClosed ||
          session != _sessionGeneration ||
          holdRevision != _holdGeneration ||
          state.maGiuCho != holdId) {
        return;
      }
      if (status['trangThai'] == 'HET_HAN' || status['trangThai'] == 'DA_HUY') {
        final prefs = await SharedPreferences.getInstance();
        if (isClosed || session != _sessionGeneration) return;
        await prefs.remove('persistedMaGiuCho');
        if (isClosed || session != _sessionGeneration) return;
        emit(
          state.copyWith(clearReservation: true, isReservationExpired: true),
        );
      } else if (status['trangThai'] == 'DA_CHUYEN_HOP_DONG') {
        final recoveredId = await _repository.getContractIdByHold(holdId);
        if (isClosed || session != _sessionGeneration) return;
        if (recoveredId != null) {
          final prefs = await SharedPreferences.getInstance();
          if (isClosed || session != _sessionGeneration) return;
          await prefs.remove('persistedMaGiuCho');
          if (isClosed || session != _sessionGeneration) return;
          await _acceptCreatedContract(recoveredId, const {}, state, emit);
        }
      } else if (status['trangThai'] == 'DANG_GIU') {
        _acceptCartSnapshot(status, state, emit);
      }
    } catch (_) {
      // Ignore network errors, do not treat as expired.
    }
  }

  Future<void> _onFetchActiveReservation(
    FetchActiveReservation event,
    Emitter<RentalState> emit,
  ) async {
    if (_editingHold ||
        state.isCreatingReservation ||
        state.isCreatingContract ||
        state.contractPriceReview != null) {
      return;
    }
    final session = _sessionGeneration;
    final revision = _holdGeneration;
    final activeId = state.maGiuCho;
    emit(state.copyWith(isSyncingReservation: true));

    if (state.maGiuCho != null) {
      try {
        final status = await _repository.getReservationStatus(state.maGiuCho!);
        if (isClosed || session != _sessionGeneration) return;
        if (revision != _holdGeneration || state.maGiuCho != activeId) {
          emit(state.copyWith(isSyncingReservation: false));
          return;
        }
        if (status['trangThai'] == 'HET_HAN' ||
            status['trangThai'] == 'DA_HUY') {
          emit(
            state.copyWith(
              clearReservation: true,
              isReservationExpired: true,
              isSyncingReservation: false,
            ),
          );
          return;
        } else if (status['trangThai'] == 'DA_CHUYEN_HOP_DONG') {
          final recoveredId = await _repository.getContractIdByHold(
            state.maGiuCho!,
          );
          if (isClosed || session != _sessionGeneration) return;
          if (recoveredId != null) {
            await _acceptCreatedContract(recoveredId, const {}, state, emit);
            return;
          }
        }
        if (status['trangThai'] == 'DANG_GIU') {
          _acceptCartSnapshot(status, state, emit);
          return;
        }
      } catch (_) {
        if (isClosed || session != _sessionGeneration) return;
        emit(state.copyWith(isSyncingReservation: false));
        return;
      }
    } else {
      // COLD START:
      final prefs = await SharedPreferences.getInstance();
      if (isClosed || session != _sessionGeneration) return;
      final persistedMaGiuCho = prefs.getString('persistedMaGiuCho');

      if (persistedMaGiuCho != null) {
        try {
          final status = await _repository.getReservationStatus(
            persistedMaGiuCho,
          );
          if (isClosed || session != _sessionGeneration) return;
          if (status['trangThai'] == 'DANG_GIU') {
            if (status['cartItems'] is List) {
              add(
                AdoptCartCheckout(
                  status,
                  (status['cartItems'] as List)
                      .map(
                        (j) => DioCartRepository.fromJson(
                          Map<String, dynamic>.from(j as Map),
                        ),
                      )
                      .toList(),
                ),
              );
              return;
            }
            emit(
              state.copyWith(
                isSyncingReservation: false,
                reservationError:
                    'Không thể khôi phục lựa chọn. Hãy kiểm tra lại giữ chỗ; chưa hủy lượt trên server.',
              ),
            );
            return;
          } else if (status['trangThai'] == 'HET_HAN' ||
              status['trangThai'] == 'DA_HUY') {
            await prefs.remove('persistedMaGiuCho');
          } else if (status['trangThai'] == 'DA_CHUYEN_HOP_DONG') {
            final recoveredId = await _repository.getContractIdByHold(
              persistedMaGiuCho,
            );
            if (isClosed || session != _sessionGeneration) return;
            if (recoveredId != null) {
              await prefs.remove('persistedMaGiuCho');
              if (isClosed || session != _sessionGeneration) return;
              await _acceptCreatedContract(recoveredId, const {}, state, emit);
              return;
            }
          }
        } catch (_) {
          // ignore
        }
      }
    }

    if (isClosed || session != _sessionGeneration) return;
    emit(state.copyWith(isSyncingReservation: false));
  }

  Future<void> _onCreateContract(
    CreateContract event,
    Emitter<RentalState> emit,
  ) async {
    if (_editingHold ||
        state.maGiuCho == null ||
        state.contractId != null ||
        !state.isConfirmed ||
        !state.isValidToRent ||
        !state.isCriteriaMatchingReservation ||
        state.isCreatingContract ||
        state.isCreatingReservation ||
        state.isChecking ||
        state.cartEditNeedsReconciliation ||
        state.isReservationExpired) {
      return;
    }
    final session = _sessionGeneration;
    final holdId = state.maGiuCho!;
    final before = state;
    ++_holdGeneration;
    emit(state.copyWith(isCreatingContract: true, createContractError: null));

    try {
      final identity = await checkRentalIdentity();
      if (isClosed || session != _sessionGeneration) return;
      if (!identity.isEligible) {
        emit(
          state.copyWith(isCreatingContract: false, identityCheck: identity),
        );
        return;
      }
      if (!state.isConfirmed ||
          !state.isValidToRent ||
          !state.isCriteriaMatchingReservation ||
          (state.initialTimeRemaining != null &&
              state.initialTimeRemaining! <= reservationStopwatch.elapsed)) {
        emit(
          state.copyWith(
            isCreatingContract: false,
            createContractError:
                'Vui lòng kiểm tra lại lựa chọn và thời hạn giữ chỗ trước khi lập hợp đồng.',
          ),
        );
        return;
      }
      final result = await _repository.createContract(holdId);
      if (isClosed || session != _sessionGeneration) return;
      final contractId = result['maHopDong'] as String;

      final prefs = await SharedPreferences.getInstance();
      if (isClosed || session != _sessionGeneration) return;
      await prefs.remove('persistedMaGiuCho');
      if (isClosed || session != _sessionGeneration) return;
      await _acceptCreatedContract(contractId, result, before, emit);
    } on ContractAlreadyCreatedException catch (e) {
      if (isClosed || session != _sessionGeneration) return;
      final prefs = await SharedPreferences.getInstance();
      if (isClosed || session != _sessionGeneration) return;
      await prefs.remove('persistedMaGiuCho');
      if (isClosed || session != _sessionGeneration) return;
      await _acceptCreatedContract(e.maHopDong, const {}, before, emit);
    } catch (e) {
      if (isClosed || session != _sessionGeneration) return;
      String errorMessage = customerErrorMessage(e);

      // If there's a timeout or network error, verify with backend
      try {
        final actualHold = await _repository.getReservationStatus(holdId);
        if (isClosed || session != _sessionGeneration) return;
        if (actualHold['trangThai'] == 'DA_CHUYEN_HOP_DONG') {
          // Attempt to fetch the contract ID
          final recoveredId = await _repository.getContractIdByHold(holdId);
          if (isClosed || session != _sessionGeneration) return;
          if (recoveredId != null) {
            final prefs = await SharedPreferences.getInstance();
            if (isClosed || session != _sessionGeneration) return;
            await prefs.remove('persistedMaGiuCho');
            if (isClosed || session != _sessionGeneration) return;
            await _acceptCreatedContract(recoveredId, const {}, before, emit);
            return;
          }
          errorMessage =
              'Hợp đồng đã được tạo thành công nhưng kết nối bị gián đoạn. Vui lòng thử lại để tải dữ liệu.';
        }
      } catch (_) {}
      if (isClosed || session != _sessionGeneration) return;
      emit(
        state.copyWith(
          isCreatingContract: false,
          createContractError: errorMessage,
          cartEditNeedsReconciliation:
              e is RentalRequestFailure && e.code == 'CART_VERSION_CONFLICT'
                  ? true
                  : state.cartEditNeedsReconciliation,
        ),
      );
    }
  }

  Future<void> _acceptCreatedContract(
    String id,
    Map<String, dynamic> response,
    RentalState before,
    Emitter<RentalState> emit,
  ) async {
    final session = _sessionGeneration;
    num? rental, deposit;
    var actual = response;
    bool validAmount(Object? value) =>
        value is num && value.isFinite && value >= 0;
    try {
      if (!validAmount(actual['tongTien']) ||
          !validAmount(actual['tongTienCoc'])) {
        actual = await _repository.getContractPrice(id);
      }
      if (actual['maHopDong'] == id &&
          validAmount(actual['tongTien']) &&
          validAmount(actual['tongTienCoc'])) {
        rental = actual['tongTien'] as num;
        deposit = actual['tongTienCoc'] as num;
      }
    } catch (_) {
      // Creation may already be committed. Only retry the price GET, never POST.
    }
    if (isClosed || emit.isDone || session != _sessionGeneration) return;
    final previous = before.contractPriceReview;
    final quotedRental =
        previous?.quotedRental ??
        (before.priceQuote == null ? null : before.rentalAfterDiscount);
    final quotedDeposit =
        previous?.quotedDeposit ??
        (before.priceQuote == null ? null : before.deposit);
    final changed =
        rental != null &&
        deposit != null &&
        ((quotedRental != null &&
                RentalMoney.cents(quotedRental) != RentalMoney.cents(rental)) ||
            (quotedDeposit != null &&
                RentalMoney.cents(quotedDeposit) !=
                    RentalMoney.cents(deposit)));
    final reviewRequired = rental == null || deposit == null || changed;
    emit(
      state.copyWith(
        isCreatingContract: false,
        isCreatingReservation: false,
        isSyncingReservation: false,
        contractId: reviewRequired ? null : id,
        contractPriceReview:
            reviewRequired
                ? ContractPriceReview(
                  contractId: id,
                  quotedRental: quotedRental,
                  quotedDeposit: quotedDeposit,
                  rental: rental,
                  deposit: deposit,
                )
                : null,
        clearContractPriceReview: !reviewRequired,
        createContractError: null,
      ),
    );
  }
}
