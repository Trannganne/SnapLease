enum RentalIdentityStatus { eligible, incomplete, pending, rejected }

class RentalIdentityCheck {
  final RentalIdentityStatus status;
  final String? reason;

  const RentalIdentityCheck(this.status, {this.reason});

  bool get isEligible => status == RentalIdentityStatus.eligible;
}
