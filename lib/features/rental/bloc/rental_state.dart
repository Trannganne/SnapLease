import 'package:equatable/equatable.dart';
import '../../../core/config/app_config.dart';
import '../../../core/formatters/rental_time_formatter.dart';
import '../../../domain/entities/device_detail.dart';
import '../../../domain/entities/customer_profile.dart';
import '../../cart/domain/models/cart_item_model.dart';
import '../domain/rental_quote.dart';
import '../../identity_verification/models/rental_identity_check.dart';

class RentalState extends Equatable {
  final List<CartItemModel> cartItems;
  final String? cartEditError;
  final bool cartEditNeedsReconciliation;
  final DeviceDetail? selectedDevice;
  final DateTime? pickupDate;
  final DateTime? returnDate;
  final String? branchId;
  final int quantity;
  final int? availableQuantity;
  final Map<String, dynamic>? priceQuote;
  final bool isChecking;
  final String? checkError;
  final bool isConfirmed;
  final bool showInsufficientDeviceDialog;
  final bool showBranchNotFoundDialog;

  // Reservation
  final String? idempotencyKey;
  final String? maGiuCho;
  final Duration? initialTimeRemaining;
  final DateTime? reservationServerTime;
  final bool isSyncingReservation;
  final bool daXacNhanThongTin;
  final bool isCreatingReservation;
  final String? reservationError;
  final bool isReservationExpired;

  final String? reservedBranchId;
  final DateTime? reservedPickupDate;
  final DateTime? reservedReturnDate;
  final int? reservedQuantity;

  // Profile
  final CustomerProfile? customerProfile;
  final bool isLoadingProfile;
  final String? profileError;
  final RentalIdentityCheck? identityCheck;

  // Contract
  final bool isCreatingContract;
  final String? contractId;
  final String? createContractError;
  final ContractPriceReview? contractPriceReview;

  const RentalState({
    this.cartItems = const [],
    this.cartEditError,
    this.cartEditNeedsReconciliation = false,
    this.selectedDevice,
    this.pickupDate,
    this.returnDate,
    this.branchId,
    this.quantity = 1,
    this.availableQuantity,
    this.priceQuote,
    this.isChecking = false,
    this.checkError,
    this.isConfirmed = false,
    this.showInsufficientDeviceDialog = false,
    this.showBranchNotFoundDialog = false,
    this.idempotencyKey,
    this.maGiuCho,
    this.initialTimeRemaining,
    this.reservationServerTime,
    this.isSyncingReservation = false,
    this.daXacNhanThongTin = false,
    this.isCreatingReservation = false,
    this.reservationError,
    this.isReservationExpired = false,
    this.reservedBranchId,
    this.reservedPickupDate,
    this.reservedReturnDate,
    this.reservedQuantity,
    this.customerProfile,
    this.isLoadingProfile = false,
    this.profileError,
    this.identityCheck,
    this.isCreatingContract = false,
    this.contractId,
    this.createContractError,
    this.contractPriceReview,
  });

  bool get isValidToRent {
    return selectedDevice != null &&
        pickupDate != null &&
        returnDate != null &&
        branchId != null &&
        branchId!.isNotEmpty &&
        RentalTimeFormatter.periodError(pickupDate, returnDate) == null &&
        quantity > 0 &&
        availableQuantity != null &&
        availableQuantity! >= quantity &&
        priceQuote != null &&
        pricing.validationError == null &&
        contractPriceReview == null &&
        !cartEditNeedsReconciliation &&
        !isReservationExpired &&
        !isSyncingReservation &&
        !isChecking &&
        checkError == null;
  }

  bool get isCriteriaMatchingReservation {
    if (maGiuCho == null) return true;
    return branchId == reservedBranchId &&
        pickupDate == reservedPickupDate &&
        returnDate == reservedReturnDate &&
        quantity == reservedQuantity;
  }

  bool get isValidForDemo {
    return selectedDevice != null &&
        pickupDate != null &&
        returnDate != null &&
        branchId != null &&
        quantity > 0;
  }

  RentalPricing get pricing =>
      RentalPricing.fromJson(priceQuote!, quantity: quantity);

  int get rentalDays {
    if (priceQuote != null) return pricing.days;
    if (AppConfig.enableDemoMode) {
      if (pickupDate != null && returnDate != null) {
        final diff = returnDate!.difference(pickupDate!).inDays;
        return diff > 0 ? diff : 1;
      }
      return 1;
    }
    throw StateError('Chưa có báo giá từ server');
  }

  num get dailyPrice {
    if (priceQuote != null) return pricing.dailyTotal;
    if (AppConfig.enableDemoMode) return 500000;
    throw StateError('Chưa có báo giá từ server');
  }

  num get subtotal {
    if (priceQuote != null) return pricing.originalRental;
    if (AppConfig.enableDemoMode) return dailyPrice * rentalDays * quantity;
    throw StateError('Chưa có báo giá từ server');
  }

  num? get discountPercent =>
      priceQuote == null ? null : pricing.promotionPercent;
  num get discountAmount =>
      priceQuote == null ? 0 : pricing.promotionDiscount ?? 0;
  num get catalogDiscountAmount =>
      priceQuote == null ? 0 : pricing.catalogDiscount ?? 0;
  bool get showPromotion => priceQuote != null && pricing.showPromotion;
  String get promotionLabel => pricing.promotionLabel;
  bool get hasOriginalPrice => priceQuote != null && pricing.hasOriginal;
  bool get promotionDetailsMissing =>
      priceQuote != null &&
      !pricing.catalogOnly &&
      (!pricing.hasPromotionMetadata || !pricing.hasCatalog);
  num get rentalAfterDiscount => priceQuote == null ? subtotal : pricing.rental;

  num get deposit {
    if (priceQuote != null) return pricing.deposit;
    if (AppConfig.enableDemoMode) return 5000000 * quantity;
    throw StateError('Chưa có báo giá từ server');
  }

  num get totalPayment => RentalMoney.sum([rentalAfterDiscount, deposit]);

  RentalState copyWith({
    List<CartItemModel>? cartItems,
    String? cartEditError,
    bool? cartEditNeedsReconciliation,
    DeviceDetail? selectedDevice,
    DateTime? pickupDate,
    DateTime? returnDate,
    String? branchId,
    int? quantity,
    int? availableQuantity,
    Map<String, dynamic>? priceQuote,
    bool? isChecking,
    String? checkError,
    bool? isConfirmed,
    String? idempotencyKey,
    String? maGiuCho,
    Duration? initialTimeRemaining,
    DateTime? reservationServerTime,
    bool? isSyncingReservation,
    bool? daXacNhanThongTin,
    bool? isCreatingReservation,
    String? reservationError,
    bool? isReservationExpired,
    String? reservedBranchId,
    DateTime? reservedPickupDate,
    DateTime? reservedReturnDate,
    int? reservedQuantity,
    CustomerProfile? customerProfile,
    bool? isLoadingProfile,
    String? profileError,
    RentalIdentityCheck? identityCheck,
    bool? showInsufficientDeviceDialog,
    bool? showBranchNotFoundDialog,
    bool? isCreatingContract,
    String? contractId,
    String? createContractError,
    ContractPriceReview? contractPriceReview,
    bool clearContractPriceReview = false,
    bool clearAvailability = false,
    bool clearReservation = false,
    bool clearContract = false,
    bool clearBranch = false,
  }) {
    return RentalState(
      cartItems: clearReservation ? const [] : (cartItems ?? this.cartItems),
      cartEditError: cartEditError,
      cartEditNeedsReconciliation:
          clearReservation
              ? false
              : (cartEditNeedsReconciliation ??
                  this.cartEditNeedsReconciliation),
      selectedDevice: selectedDevice ?? this.selectedDevice,
      pickupDate: pickupDate ?? this.pickupDate,
      returnDate: returnDate ?? this.returnDate,
      branchId: clearBranch ? null : (branchId ?? this.branchId),
      quantity: quantity ?? this.quantity,
      availableQuantity:
          clearAvailability
              ? null
              : (availableQuantity ?? this.availableQuantity),
      priceQuote: clearAvailability ? null : (priceQuote ?? this.priceQuote),
      isChecking: isChecking ?? this.isChecking,
      checkError: clearAvailability ? null : (checkError ?? this.checkError),
      isConfirmed: clearReservation ? false : (isConfirmed ?? this.isConfirmed),
      idempotencyKey:
          clearReservation ? null : (idempotencyKey ?? this.idempotencyKey),
      maGiuCho: clearReservation ? null : (maGiuCho ?? this.maGiuCho),
      initialTimeRemaining:
          clearReservation
              ? null
              : (initialTimeRemaining ?? this.initialTimeRemaining),
      reservationServerTime:
          clearReservation
              ? null
              : (reservationServerTime ?? this.reservationServerTime),
      isSyncingReservation:
          clearReservation
              ? false
              : (isSyncingReservation ?? this.isSyncingReservation),
      daXacNhanThongTin: daXacNhanThongTin ?? this.daXacNhanThongTin,
      isCreatingReservation:
          isCreatingReservation ?? this.isCreatingReservation,
      reservationError: clearReservation ? null : reservationError,
      isReservationExpired:
          clearReservation
              ? (isReservationExpired ?? false)
              : (isReservationExpired ?? this.isReservationExpired),
      reservedBranchId:
          clearReservation ? null : (reservedBranchId ?? this.reservedBranchId),
      reservedPickupDate:
          clearReservation
              ? null
              : (reservedPickupDate ?? this.reservedPickupDate),
      reservedReturnDate:
          clearReservation
              ? null
              : (reservedReturnDate ?? this.reservedReturnDate),
      reservedQuantity:
          clearReservation ? null : (reservedQuantity ?? this.reservedQuantity),
      customerProfile: customerProfile ?? this.customerProfile,
      isLoadingProfile: isLoadingProfile ?? this.isLoadingProfile,
      profileError: profileError,
      identityCheck: identityCheck,
      showInsufficientDeviceDialog:
          showInsufficientDeviceDialog ?? this.showInsufficientDeviceDialog,
      showBranchNotFoundDialog:
          showBranchNotFoundDialog ?? this.showBranchNotFoundDialog,
      isCreatingContract: isCreatingContract ?? this.isCreatingContract,
      contractId: clearContract ? null : (contractId ?? this.contractId),
      createContractError: clearContract ? null : createContractError,
      contractPriceReview:
          clearContract || clearContractPriceReview || clearReservation
              ? null
              : (contractPriceReview ?? this.contractPriceReview),
    );
  }

  @override
  List<Object?> get props => [
    cartItems,
    cartEditError,
    cartEditNeedsReconciliation,
    selectedDevice,
    pickupDate,
    returnDate,
    branchId,
    quantity,
    availableQuantity,
    priceQuote,
    isChecking,
    checkError,
    isConfirmed,
    idempotencyKey,
    maGiuCho,
    initialTimeRemaining,
    reservationServerTime,
    isSyncingReservation,
    daXacNhanThongTin,
    isCreatingReservation,
    reservationError,
    isReservationExpired,
    reservedBranchId,
    reservedPickupDate,
    reservedReturnDate,
    reservedQuantity,
    customerProfile,
    isLoadingProfile,
    profileError,
    identityCheck,
    showInsufficientDeviceDialog,
    showBranchNotFoundDialog,
    isCreatingContract,
    contractId,
    createContractError,
    contractPriceReview,
  ];
}
