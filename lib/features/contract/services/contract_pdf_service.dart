import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';
import '../domain/models/signature_result_model.dart';
import '../domain/models/handover_models.dart';
import '../domain/models/contract_payment_summary.dart';
import '../domain/models/rental_terms.dart';
import '../domain/models/extension_models.dart';
import '../domain/models/contract_cancellation_summary.dart';
import '../domain/models/contract_return_deadline.dart';
import '../domain/models/contract_promotion.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';

class ContractModel {
  final bool? canExtend;
  final String? extensionBlockedReason;
  final Map<String, dynamic>? lateReturn;
  final List<Map<String, dynamic>> cancellations;
  final List<Map<String, dynamic>> cancellationRefunds;
  final CancellationReconciliation? cancellationReconciliation;
  final String contractId;
  final String? customerId;
  // Null means the server has not supplied the confirmation state.
  final bool? daXacNhanBanGiao;
  final DateTime date;
  final String lessorName;
  final String lessorAddress;
  final String lessorPhone;
  final String lesseeName;
  final String lesseeId;
  final String lesseePhone;
  final String deviceName;
  final String deviceModel;
  final int quantity;
  final num? pricePerDay;
  final DateTime pickupDate;
  final DateTime returnDate;
  final int rentalDays;
  final String branchName;
  final String? branchId;
  final num rentalTotal;
  final num deposit;
  final num totalAmount;
  final num? originalCatalogTotal;
  final ContractPromotion? promotion;
  final String? status;
  final SignatureResultModel? signatureResult;
  final String? deviceImageUrl;
  final List<BookedContractDevice> bookedDevices;
  final List<AssignedContractDevice> assignedDevices;
  final DateTime? signedAt;
  final String? signingMethod;
  final bool? signedPdfAvailable;
  final bool? termsAccepted;
  final String? termsVersion;
  final ContractPaymentSummary payments;
  final List<Map<String, dynamic>> extensions;
  final DateTime? serverTimeUtc;
  final DateTime? receivedAtUtc;
  final DateTime? backendEffectiveReturnDate;

  bool get pendingHandoverConfirmation =>
      status == 'DANG_THUE' &&
      daXacNhanBanGiao == false &&
      assignedDevices.isNotEmpty &&
      assignedDevices.every((device) => device.handedOverAt != null);

  ContractReturnDeadline get returnDeadline => ContractReturnDeadline(
    contractId: contractId,
    status: status,
    due: effectiveReturnDate,
    serverTimeUtc: serverTimeUtc,
    receivedAtUtc: receivedAtUtc ?? DateTime.now().toUtc(),
    hasOutstandingDevices: assignedDevices.any(
      (d) => d.handedOverAt != null && d.returnedAt == null,
    ),
    anyDeviceReturned: assignedDevices.any((d) => d.returnedAt != null),
    canExtend: canExtend == true,
    extensionBlockedReason: extensionBlockedReason,
    pendingExtension: extensions.any(
      (row) => ['CHO_XAC_NHAN', 'CHO_KY'].contains(row['trangThai']),
    ),
  );

  ContractCancellationSummary? get cancellation =>
      status == 'DA_HUY'
          ? cancellationReconciliation != null
              ? ContractCancellationSummary.fromReconciliation(
                cancellationReconciliation!,
              )
              : ContractCancellationSummary.fromApprovedRequests(cancellations)
          : null;

  static const storeDepositCancellationReason =
      'Hợp đồng chọn thanh toán cọc tại cửa hàng không hỗ trợ tự hủy trên ứng dụng. Vui lòng liên hệ cửa hàng để được hỗ trợ.';

  bool get hasStoreDeposit => payments.receipts.any(
    (payment) => payment.type == 'TIEN_COC' && payment.method == 'TIEN_MAT',
  );

  String? get cancellationBlockedReason {
    if (!['CHO_KY', 'DA_KY', 'CHO_BAN_GIAO'].contains(status)) {
      return 'Trạng thái hợp đồng hiện tại không hỗ trợ tự hủy.';
    }
    if (hasStoreDeposit) return storeDepositCancellationReason;
    if (assignedDevices.any((device) => device.handedOverAt != null)) {
      return 'Hợp đồng đã bàn giao thiết bị không hỗ trợ tự hủy.';
    }
    if (!payments.complete ||
        payments.receipts.any(
          (payment) => payment.type == 'TIEN_COC' && payment.method.isEmpty,
        )) {
      return 'Chưa đủ dữ liệu thanh toán để xác nhận điều kiện hủy. Vui lòng tải lại hợp đồng.';
    }
    if (status == 'CHO_KY') {
      return payments.receipts.any(
            (payment) =>
                ['CHO_THANH_TOAN', 'THANH_CONG'].contains(payment.status),
          )
          ? 'Hợp đồng đã có thanh toán hoặc giao dịch đang xử lý, không thể tự hủy.'
          : null;
    }
    if (termsAccepted != true || termsVersion != RentalTerms.version) {
      return 'Hợp đồng chưa có xác nhận điều khoản ${RentalTerms.version} theo yêu cầu của backend. Vui lòng liên hệ cửa hàng.';
    }
    return null;
  }

  DateTime get serverNowUtc =>
      serverTimeUtc == null || receivedAtUtc == null
          ? DateTime.now().toUtc()
          : serverTimeUtc!.add(
            DateTime.now().toUtc().difference(receivedAtUtc!),
          );

  ExtensionSummary? get latestExtension {
    final row = ExtensionSummary.latestRow(extensions);
    return row == null ? null : ExtensionSummary.fromJson(row);
  }

  DateTime get effectiveReturnDate {
    if (backendEffectiveReturnDate != null) return backendEffectiveReturnDate!;
    var due = returnDate;
    for (final row in extensions) {
      final date = DateTime.tryParse(row['thoiHanTraMoi']?.toString() ?? '');
      if (['DA_XAC_NHAN', 'DA_HIEU_LUC'].contains(row['trangThai']) &&
          date != null &&
          ContractReturnDeadline.rentalUtc(
            date,
          ).isAfter(ContractReturnDeadline.rentalUtc(due))) {
        due = date;
      }
    }
    return due;
  }

  DateTime? get proposedReturnDate {
    for (final row in extensions.reversed) {
      if (['CHO_XAC_NHAN', 'CHO_KY'].contains(row['trangThai'])) {
        return DateTime.tryParse(row['thoiHanTraMoi']?.toString() ?? '');
      }
    }
    return null;
  }

  bool get requiresSignedPdf =>
      signedAt != null ||
      signatureResult != null ||
      [
        'DA_KY',
        'CHO_BAN_GIAO',
        'DANG_THUE',
        'CHO_HOAN_TRA',
        'HOAN_THANH',
      ].contains(status);

  ContractModel({
    this.canExtend,
    this.extensionBlockedReason,
    this.lateReturn,
    this.cancellations = const [],
    this.cancellationRefunds = const [],
    this.cancellationReconciliation,
    required this.contractId,
    this.customerId,
    this.daXacNhanBanGiao,
    required this.date,
    required this.lessorName,
    required this.lessorAddress,
    required this.lessorPhone,
    required this.lesseeName,
    required this.lesseeId,
    required this.lesseePhone,
    required this.deviceName,
    required this.deviceModel,
    required this.quantity,
    required this.pricePerDay,
    required this.pickupDate,
    required this.returnDate,
    required this.rentalDays,
    required this.branchName,
    this.branchId,
    required this.rentalTotal,
    required this.deposit,
    required this.totalAmount,
    this.originalCatalogTotal,
    this.promotion,
    this.status,
    this.signatureResult,
    this.deviceImageUrl,
    this.bookedDevices = const [],
    this.assignedDevices = const [],
    this.signedAt,
    this.signingMethod,
    this.signedPdfAvailable,
    this.termsAccepted,
    this.termsVersion,
    this.payments = const ContractPaymentSummary(),
    this.extensions = const [],
    this.serverTimeUtc,
    this.receivedAtUtc,
    this.backendEffectiveReturnDate,
  });

  ContractModel copyWith({
    List<Map<String, dynamic>>? extensions,
    String? contractId,
    DateTime? date,
    String? lessorName,
    String? lessorAddress,
    String? lessorPhone,
    String? lesseeName,
    String? lesseeId,
    String? lesseePhone,
    String? deviceName,
    String? deviceModel,
    int? quantity,
    num? pricePerDay,
    DateTime? pickupDate,
    DateTime? returnDate,
    int? rentalDays,
    String? branchName,
    String? branchId,
    num? rentalTotal,
    num? deposit,
    num? totalAmount,
    String? status,
    SignatureResultModel? signatureResult,
    String? deviceImageUrl,
    CancellationReconciliation? cancellationReconciliation,
  }) {
    return ContractModel(
      serverTimeUtc: serverTimeUtc,
      receivedAtUtc: receivedAtUtc,
      backendEffectiveReturnDate: backendEffectiveReturnDate,
      canExtend: canExtend,
      extensionBlockedReason: extensionBlockedReason,
      lateReturn: lateReturn,
      cancellations: cancellations,
      cancellationRefunds: cancellationRefunds,
      cancellationReconciliation:
          cancellationReconciliation ?? this.cancellationReconciliation,
      contractId: contractId ?? this.contractId,
      customerId: customerId,
      daXacNhanBanGiao: daXacNhanBanGiao,
      date: date ?? this.date,
      lessorName: lessorName ?? this.lessorName,
      lessorAddress: lessorAddress ?? this.lessorAddress,
      lessorPhone: lessorPhone ?? this.lessorPhone,
      lesseeName: lesseeName ?? this.lesseeName,
      lesseeId: lesseeId ?? this.lesseeId,
      lesseePhone: lesseePhone ?? this.lesseePhone,
      deviceName: deviceName ?? this.deviceName,
      deviceModel: deviceModel ?? this.deviceModel,
      quantity: quantity ?? this.quantity,
      pricePerDay: pricePerDay ?? this.pricePerDay,
      pickupDate: pickupDate ?? this.pickupDate,
      returnDate: returnDate ?? this.returnDate,
      rentalDays: rentalDays ?? this.rentalDays,
      branchName: branchName ?? this.branchName,
      branchId: branchId ?? this.branchId,
      rentalTotal: rentalTotal ?? this.rentalTotal,
      deposit: deposit ?? this.deposit,
      totalAmount: totalAmount ?? this.totalAmount,
      originalCatalogTotal: originalCatalogTotal,
      promotion: promotion,
      status: status ?? this.status,
      signatureResult: signatureResult ?? this.signatureResult,
      deviceImageUrl: deviceImageUrl ?? this.deviceImageUrl,
      bookedDevices: bookedDevices,
      assignedDevices: assignedDevices,
      signedAt: signedAt,
      signingMethod: signingMethod,
      signedPdfAvailable: signedPdfAvailable,
      termsAccepted: termsAccepted,
      termsVersion: termsVersion,
      payments: payments,
      extensions: extensions ?? this.extensions,
    );
  }
}

class ContractPdfService {
  static const _storeSignatureAsset =
      'assets/signatures/snaplease_store_signature.png';

  Future<Uint8List> generateContractPdf(
    ContractModel contract, {
    Uint8List? signaturePngBytes,
  }) async {
    if (contract.requiresSignedPdf) {
      throw StateError('Hợp đồng đã ký phải dùng bản PDF đã lưu từ backend.');
    }

    // Authorized for every SnapLease branch. This image does not record a
    // separate electronic signing event or change the contract's status.
    final storeSignature =
        contract.lessorName.trim().toUpperCase() == 'SNAPLEASE'
            ? pw.MemoryImage(
              (await rootBundle.load(
                _storeSignatureAsset,
              )).buffer.asUint8List(),
            )
            : null;
    final pdf = pw.Document();

    pw.Font? regularFont;
    pw.Font? boldFont;
    pw.Font? italicFont;
    try {
      regularFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/times_new_roman.ttf'),
      );
      boldFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/times_new_roman_bold.ttf'),
      );
      // Fallback to regular if italic is not available
      italicFont = regularFont;
    } catch (e) {
      debugPrint('Error loading fonts for PDF: $e');
    }

    const currencyFormatter = AppMoneyFormatter();
    final dateFormatter = DateFormat('dd/MM/yyyy');

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 44, vertical: 36),
        theme: pw.ThemeData.withFont(
          base: regularFont,
          bold: boldFont,
          italic: italicFont,
        ).copyWith(
          defaultTextStyle: const pw.TextStyle(fontSize: 12, lineSpacing: 1.5),
        ),
        footer:
            (context) => pw.Padding(
              padding: const pw.EdgeInsets.only(top: 8),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      'Hợp đồng số: ${contract.contractId}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Text(
                    'Trang ${context.pageNumber}/${context.pagesCount}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
        build: (pw.Context context) {
          return [
            _buildHeader(contract, dateFormatter),
            pw.SizedBox(height: 16),
            _buildPartiesInfo(contract),
            pw.SizedBox(height: 8),
            _buildArticle1(contract, currencyFormatter),
            if (contract.termsVersion == RentalTerms.version)
              ..._buildCurrentArticles(contract, currencyFormatter)
            else ...[
              _buildArticle2(contract, dateFormatter),
              _buildArticle3(contract, currencyFormatter),
              _buildArticle4(),
              _buildArticle5(),
              _buildArticle6(),
              _buildArticle7(),
              _buildArticle8(),
              _buildArticle9(),
            ],
            pw.SizedBox(height: 32),
            _buildSignatures(contract, signaturePngBytes, storeSignature),
          ];
        },
      ),
    );

    return pdf.save();
  }

  // Presentation of the current agreed policy only. RentalTerms and the
  // original contract/snapshot data are never rewritten by PDF generation.
  List<pw.Widget> _buildCurrentArticles(
    ContractModel contract,
    AppMoneyFormatter money,
  ) {
    final time = DateFormat("HH:mm 'ngày' dd/MM/yyyy");
    DateTime vietnam(DateTime value) =>
        value.isUtc ? value.add(const Duration(hours: 7)) : value;
    return [
      ..._article('Điều 2. MỤC ĐÍCH VÀ THỜI HẠN THUÊ', [
        '2.1. Bên A thuê thiết bị nêu tại Điều 1 để phục vụ học tập, chụp ảnh cá nhân hoặc các mục đích hợp pháp khác theo thỏa thuận của hai bên.',
        '2.2. Thời hạn thuê: từ ${time.format(vietnam(contract.pickupDate))} đến ${time.format(vietnam(contract.returnDate))}. Các mốc thời gian trong hợp đồng được xác định theo giờ Việt Nam.',
        '2.3. Bên A có trách nhiệm trả thiết bị theo thời hạn có hiệu lực đã thỏa thuận. Việc điều chỉnh thời hạn thuê chỉ thực hiện theo phụ lục gia hạn hợp lệ quy định tại Điều 8.',
      ]),
      ..._article('Điều 3. TIỀN THUÊ, TIỀN ĐẶT CỌC VÀ THANH TOÁN', [
        '3.1. Tổng tiền thuê theo hợp đồng là ${money.format(contract.rentalTotal)}; tiền đặt cọc là ${money.format(contract.deposit)}. Tiền đặt cọc được đối soát riêng với tiền thuê trả trước và bảo đảm nghĩa vụ thuê, hoàn trả thiết bị, bồi thường thiệt hại nếu có.',
        '3.2. Phương thức thanh toán thực hiện theo thỏa thuận được xác nhận giữa hai bên. Việc bàn giao thiết bị được thực hiện sau khi khoản thanh toán tiền cọc được xác nhận.',
        '3.3. Khi trả thiết bị, hai bên đối chiếu các khoản tiền thuê, chi phí gia hạn, tiền trả trễ và bồi thường đã được xác nhận để quyết toán. Các khoản đã thu được ghi nhận khi đối soát, không thu lại phần nghĩa vụ đã thanh toán.',
        '3.4. Giấy tờ tùy thân được sử dụng để xác minh thông tin. Bên A không phải giao giữ căn cước công dân vật lý làm tài sản cầm cố.',
      ]),
      ..._article('Điều 4. QUYỀN VÀ NGHĨA VỤ CỦA BÊN A', [
        '4.1. Bên A có trách nhiệm thanh toán theo thỏa thuận; sử dụng, bảo quản thiết bị đúng mục đích, công dụng; không cho bên thứ ba thuê hoặc mượn lại nếu chưa có sự đồng ý bằng văn bản của Bên B.',
        '4.2. Bên A có trách nhiệm hoàn trả thiết bị, phụ kiện đúng số lượng, thời hạn và tình trạng đã nhận, trừ hao mòn tự nhiên; thực hiện nghĩa vụ bồi thường do lỗi của mình theo Điều 9.',
        '4.3. Bên A có quyền nhận thiết bị đúng thỏa thuận, yêu cầu sửa chữa, bảo dưỡng theo hợp đồng đối với hư hỏng, khuyết tật không do lỗi của Bên A. Trường hợp Bên B có lỗi dẫn đến không thể giao thiết bị, việc đối soát, hoàn tiền thực hiện theo Điều 7.',
      ]),
      ..._article('Điều 5. QUYỀN VÀ NGHĨA VỤ CỦA BÊN B', [
        '5.1. Bên B có trách nhiệm bảo đảm quyền sở hữu, quyền cho thuê hợp pháp; giao thiết bị đúng loại, số lượng, thời gian, địa điểm và chất lượng đã thỏa thuận; lập biên bản giao nhận và ghi nhận phụ kiện đi kèm.',
        '5.2. Bên B bảo đảm quyền sử dụng thiết bị của Bên A trong thời hạn thuê; thực hiện sửa chữa, bảo dưỡng theo thỏa thuận. Khi phát hiện việc sử dụng không đúng mục đích, Bên B thông báo để Bên A khắc phục.',
        '5.3. Bên B có quyền nhận tiền thuê, nhận lại thiết bị và yêu cầu bồi thường theo thỏa thuận khi có căn cứ về thiệt hại do lỗi của Bên A; có trách nhiệm đối chiếu các khoản đã thu, khấu trừ và phải hoàn theo Điều 10.',
      ]),
      ..._article('Điều 6. HỦY HỢP ĐỒNG TRƯỚC BÀN GIAO', [
        '6.1. Đối với hợp đồng đã ký theo phiên bản điều khoản hiện hành, việc hủy trước bàn giao được thực hiện khi chưa có bất kỳ thiết bị nào được giao cho Bên A. Mức khấu trừ được xác định theo thời điểm hủy so với giờ hẹn nhận thiết bị đã thỏa thuận.',
        '6.2. Nếu hủy trước giờ hẹn nhận ít nhất 48 giờ: khấu trừ 0%; hủy trước giờ hẹn nhận từ 24 giờ đến dưới 48 giờ: khấu trừ 30%; hủy dưới 24 giờ trước giờ hẹn nhận, đúng giờ hẹn hoặc sau giờ hẹn nhận nhưng chưa bàn giao: khấu trừ 100% tiền cọc hợp lệ thực tế đã thu thành công.',
        '6.3. Tiền cọc phải hoàn là phần cọc đã thu còn lại sau khấu trừ. Tiền thuê trả trước được đối soát hoàn riêng; khoản tiền thu thừa được hoàn đầy đủ. Việc hủy được đối soát riêng với quyết toán khi trả thiết bị; xác nhận hủy không đồng nghĩa tiền đã được chuyển hoàn.',
      ]),
      ..._article('Điều 7. KHÔNG NHẬN THIẾT BỊ VÀ TRƯỜNG HỢP NGOẠI LỆ', [
        '7.1. Việc Bên A không đến nhận sau giờ hẹn đã xác nhận 2 giờ chỉ được xử lý khi có xác nhận Bên A chưa đến làm thủ tục nhận thiết bị, lịch hẹn còn hiệu lực và cửa hàng sẵn sàng bàn giao trong giờ phục vụ.',
        '7.2. Trường hợp bất khả kháng đã được xác nhận hoặc do lỗi của Bên B, các khoản tiền đã nhận được đối soát hoàn đầy đủ. Việc bảo lưu khoản tiền hoặc thỏa thuận thuê chỉ thực hiện khi có sự đồng ý của Bên A.',
      ]),
      ..._article('Điều 8. GIA HẠN THỜI HẠN THUÊ VÀ CHI PHÍ GIA HẠN', [
        '8.1. Bên A chỉ được đề nghị gia hạn trong thời gian đang thuê, trước thời hạn trả có hiệu lực ít nhất 24 giờ. Việc gia hạn cần được Bên B chấp thuận và Bên A hoàn tất ký phụ lục. Không gia hạn hợp đồng đã quá hạn bằng việc thanh toán tiền trả trễ.',
        '8.2. Đề nghị gia hạn được xử lý trong 4 giờ làm việc của chi nhánh, nhưng không muộn hơn thời hạn trả hiện tại trừ 2 giờ. Sau khi được chấp thuận, Bên A có tối đa 2 giờ để ký phụ lục và phải hoàn tất trước thời hạn trả hiện tại.',
        '8.3. Việc chấp thuận gia hạn chưa làm thay đổi thời hạn trả. Nếu hết hạn xử lý hoặc hết hạn ký mà chưa hoàn tất thủ tục, thời hạn và các nội dung của hợp đồng gốc được giữ nguyên.',
        '8.4. Chi phí gia hạn được xác định theo tổng đơn giá thuê theo ngày của các thiết bị được gia hạn, nhân với số ngày thuê thêm. Đơn giá được lấy từ danh mục tại thời điểm hệ thống lập báo giá gia hạn và áp dụng khuyến mãi đang có hiệu lực tại thời điểm đó, nếu có. Thời gian thuê thêm được tính theo 24 giờ/ngày và làm tròn lên đến ngày nguyên. Mức phí cụ thể được ghi trong phụ lục gia hạn và được quyết toán khi trả thiết bị.',
      ]),
      ..._article('Điều 9. TRẢ TRỄ VÀ BỒI THƯỜNG THIỆT HẠI', [
        '9.1. Thời gian trả trễ được tính riêng cho từng thiết bị theo số sê-ri, từ thời hạn trả có hiệu lực đến thời điểm Bên B thực tế nhận lại thiết bị. Trả trễ không quá 2 giờ được miễn phí; trên 2 giờ, số ngày tính tiền bằng tổng số giờ trễ chia cho 24 và làm tròn lên đến ngày nguyên.',
        '9.2. Tiền trả trễ của mỗi thiết bị bằng số ngày tính tiền nhân với đơn giá thuê một ngày gốc của chính thiết bị đó; không áp dụng thêm hệ số hoặc nhân số lượng lần thứ hai. Đúng 2 giờ tính 0 ngày; từ 2 giờ 1 phút đến 24 giờ tính 1 ngày; 24 giờ 1 phút tính 2 ngày. Không có khoản miễn, giảm khác đối với tiền trả trễ theo chính sách này.',
        '9.3. Khi chưa thực tế nhận lại thiết bị, khoản tiền trả trễ mới là dự kiến. Việc sửa thời điểm nhận thực tế phải do người có thẩm quyền thực hiện, có lý do và được ghi nhận trong hồ sơ. Quy định trả trễ tại Điều này chỉ áp dụng cho hợp đồng đã ký phiên bản điều khoản hiện hành.',
        '9.4. Bên A có trách nhiệm bồi thường đối với hư hỏng, mất thiết bị hoặc phụ kiện do lỗi của mình. Chi phí sửa chữa căn cứ chi phí thực tế hoặc báo giá được hai bên xác nhận; đối với tài sản bị mất hoặc hư hỏng không thể khắc phục, giá trị bồi thường theo giá thị trường tại thời điểm thiệt hại như thỏa thuận của hai bên. Các khoản bồi thường phải được kiểm tra, xác nhận trước khi đưa vào quyết toán.',
      ]),
      ..._article('Điều 10. QUYẾT TOÁN VÀ HOÀN TIỀN', [
        '10.1. Khi hoàn trả thiết bị, hai bên ghi nhận việc nhận lại, kiểm tra tình trạng và đối chiếu các khoản phải thanh toán, các khoản đã thu. Tiền cọc được bù trừ nghĩa vụ theo kết quả quyết toán; Bên A thanh toán phần còn thiếu, Bên B hoàn trả phần còn dư theo kết quả đối soát.',
        '10.2. Khoản dự kiến phải hoàn, khoản đang chờ hoàn và khoản đã chi trả hoàn được ghi nhận riêng. Việc hủy hợp đồng hoặc xác nhận quyết toán không đồng nghĩa Bên A đã nhận tiền hoàn; việc hoàn thực tế được xác nhận theo chứng từ và nội dung ghi nhận phù hợp.',
      ]),
      ..._article('Điều 11. HIỆU LỰC VÀ ĐIỀU KHOẢN CHUNG', [
        '11.1. Hợp đồng có hiệu lực khi thủ tục ký và xác nhận hợp lệ được hoàn tất theo phương thức các bên đã thỏa thuận. Phụ lục được ký hợp lệ là bộ phận không tách rời của hợp đồng; các nội dung không được sửa đổi tại phụ lục tiếp tục có hiệu lực.',
        '11.2. Hai bên cam kết thực hiện các nội dung đã thỏa thuận; khi có vướng mắc, ưu tiên trao đổi, thương lượng. Tranh chấp không giải quyết được bằng thương lượng được xử lý theo quy định pháp luật tại cơ quan có thẩm quyền.',
        '11.3. Việc chấm dứt hoặc hủy hợp đồng được thực hiện theo các trường hợp, điều kiện đã thỏa thuận nêu trên. Các bên tiếp tục đối soát, thanh toán hoặc hoàn trả các khoản phát sinh đã được xác nhận, đồng thời lưu giữ hợp đồng và tài liệu xác nhận liên quan.',
      ]),
    ];
  }

  List<pw.Widget> _article(String title, List<String> paragraphs) => [
    pw.NewPage(freeSpace: 72),
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 5),
      child: pw.Text(
        title,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
      ),
    ),
    for (final paragraph in paragraphs)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Text(
          paragraph,
          textAlign: pw.TextAlign.justify,
          style: const pw.TextStyle(fontSize: 12),
        ),
      ),
  ];

  pw.Widget _buildHeader(ContractModel contract, DateFormat dateFormatter) {
    final date =
        contract.date.isUtc
            ? contract.date.add(const Duration(hours: 7))
            : contract.date;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text(
          'CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13),
        ),
        pw.Text(
          'Độc lập – Tự do – Hạnh phúc',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13),
        ),
        pw.Container(
          width: 120,
          height: .5,
          margin: const pw.EdgeInsets.only(top: 5),
          color: PdfColors.black,
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'HỢP ĐỒNG THUÊ THIẾT BỊ',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 16),
        ),
        pw.Text(
          'Hợp đồng số: ${contract.contractId}',
          style: pw.TextStyle(fontSize: 13),
        ),
        if (contract.termsVersion == RentalTerms.version)
          pw.Text(
            'Điều khoản áp dụng ngày ${dateFormatter.format(DateTime.parse(RentalTerms.version))}',
            style: const pw.TextStyle(fontSize: 11),
          ),
        pw.SizedBox(height: 16),
        pw.Align(
          alignment: pw.Alignment.centerLeft,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '- Căn cứ Bộ luật Dân sự số 91/2015/QH13, ngày 24/11/2015;',
                style: const pw.TextStyle(fontSize: 12),
              ),
              pw.Text(
                '- Căn cứ chức năng, nhiệm vụ, nhu cầu và khả năng thực hiện của hai bên.',
                style: const pw.TextStyle(fontSize: 12),
              ),
              pw.Text(
                '- Hai bên thống nhất giao kết Hợp đồng thuê thiết bị với các điều khoản sau đây:',
                style: const pw.TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Align(
          alignment: pw.Alignment.centerLeft,
          child: pw.Text(
            'Hôm nay, ngày ${date.day.toString().padLeft(2, '0')} tháng ${date.month.toString().padLeft(2, '0')} năm ${date.year}, tại ${contract.branchName}, các bên gồm có:',
            style: const pw.TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  pw.Widget _buildPartiesInfo(ContractModel contract) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Bên A - BÊN THUÊ:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          'Tên đại diện/Cá nhân: ${contract.lesseeName}',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Địa chỉ: ............................................................................................................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Mã số thuế/Số CCCD: ${contract.lesseeId}',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Do: ................................................................ Cấp ngày: ..............................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Điện thoại: ${contract.lesseePhone}                                   Email: .......................................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Tài khoản ngân hàng: ........................................... Tại ngân hàng: ..................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '(Sau đây gọi tắt là bên A)',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.SizedBox(height: 12),
        pw.Text(
          'Bên B - BÊN CHO THUÊ:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          'Tên đại diện/Cá nhân: ${contract.lessorName}',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Địa chỉ: ${contract.lessorAddress}',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Mã số thuế/Số CCCD: .......................................................................................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Do: ................................................................ Cấp ngày: ..............................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Điện thoại: ${contract.lessorPhone}                                   Email: .......................................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Tài khoản ngân hàng: ........................................... Tại ngân hàng: ..................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '(Sau đây gọi tắt là bên B)',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.SizedBox(height: 12),
        pw.Text(
          'Sau khi trao đổi, hai bên thống nhất nội dung hợp đồng như sau:',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle1(
    ContractModel contract,
    AppMoneyFormatter currencyFormatter,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 1. NỘI DUNG, ĐỐI TƯỢNG VÀ GIÁ CẢ CỦA HỢP ĐỒNG:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Bên B cho Bên A thuê máy ảnh, thiết bị như sau:',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.SizedBox(height: 4),
        _buildDeviceTable(contract, currencyFormatter),
        pw.SizedBox(height: 4),
        pw.Text(
          '* Giá thuê là tổng tiền thuê theo số lượng và thời gian thuê, chưa bao gồm tiền cọc.',
          style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          '2. Phụ kiện đi kèm: ..........................................................................................................................',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '3. Tiêu chuẩn chất lượng của máy, thiết bị: Tất cả máy phải đang hoạt động tốt, đạt công suất quy định của máy.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildDeviceTable(
    ContractModel contract,
    AppMoneyFormatter currencyFormatter,
  ) {
    return pw.TableHelper.fromTextArray(
      context: null,
      cellAlignment: pw.Alignment.center,
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
      cellStyle: const pw.TextStyle(fontSize: 11),
      data: <List<String>>[
        <String>[
          'STT',
          'Tên máy, thiết bị',
          'Số lượng',
          'Thời gian thuê',
          'Giá thuê (VNĐ)',
        ],
        if (contract.termsVersion == RentalTerms.version &&
            contract.bookedDevices.isNotEmpty)
          for (var index = 0; index < contract.bookedDevices.length; index++)
            <String>[
              '${index + 1}',
              contract.bookedDevices[index].name,
              contract.bookedDevices[index].quantity.toString(),
              '${contract.rentalDays} ngày',
              currencyFormatter
                  .format(contract.bookedDevices[index].rentalTotal)
                  .replaceAll('đ', '')
                  .trim(),
            ]
        else
          <String>[
            '1',
            '${contract.deviceName} ${contract.deviceModel}',
            contract.quantity.toString(),
            '${contract.rentalDays} ngày',
            currencyFormatter
                .format(contract.rentalTotal)
                .replaceAll(' đ', '')
                .replaceAll('đ', ''),
          ],
      ],
    );
  }

  pw.Widget _buildArticle2(ContractModel contract, DateFormat dateFormatter) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 2. MỤC ĐÍCH, THỜI HẠN THUÊ:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Mục đích thuê: Bên A thuê máy ảnh, thiết bị nêu tại Điều 1 để phục vụ học tập, chụp ảnh cá nhân hoặc các mục đích hợp pháp khác, không trái quy định pháp luật.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Thời hạn thuê: Từ ngày ${dateFormatter.format(contract.pickupDate)} đến hết ngày ${dateFormatter.format(contract.returnDate)}',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle3(
    ContractModel contract,
    AppMoneyFormatter currencyFormatter,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 3. TIỀN ĐẶT CỌC:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text('Bên A đặt cọc:', style: const pw.TextStyle(fontSize: 12)),
        pw.Text(
          '- Số tiền: ${currencyFormatter.format(contract.deposit)}',
          style: const pw.TextStyle(fontSize: 12),
        ),
        if (contract.termsVersion != RentalTerms.version)
          pw.Text(
            '- CCCD/CMND gốc: .........................................................................................................................',
            style: const pw.TextStyle(fontSize: 12),
          ),
        if (contract.termsVersion == RentalTerms.version)
          pw.Text(
            'Giấy tờ được dùng để xác minh thông tin; không bắt buộc giữ CCCD vật lý làm tài sản cầm cố.',
            style: const pw.TextStyle(fontSize: 12),
          ),
        pw.Text(
          'Tiền đặt cọc nhằm bảo đảm việc trả máy và bồi thường thiệt hại (nếu có).',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Sau khi kết thúc hợp đồng:',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Nếu không phát sinh hư hỏng, mất mát: hoàn trả đầy đủ.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Nếu phát sinh thiệt hại: Bên B được quyền khấu trừ tiền cọc.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          'Trường hợp tiền đặt cọc không đủ để bù đắp thiệt hại, Bên A có trách nhiệm thanh toán phần chênh lệch còn thiếu cho Bên B trong vòng 03 (ba) ngày làm việc kể từ khi có thông báo bồi thường.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle4() {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 4. THỜI HẠN VÀ PHƯƠNG THỨC THANH TOÁN:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Thời hạn thanh toán: Bên A có trách nhiệm thanh toán đầy đủ cho Bên B trong thời hạn 03 (ba) ngày làm việc kể từ ngày hai bên ký kết hợp đồng và/hoặc ký biên bản giao nhận tài sản, hoặc kể từ ngày Bên B có thông báo yêu cầu thanh toán hợp lệ.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Phương thức thanh toán: Chuyển khoản Ngân hàng hoặc tiền mặt.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle5() {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 5. QUYỀN VÀ NGHĨA VỤ BÊN A:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Bên A có các nghĩa vụ sau đây:',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '- Trả tiền thuê đúng và đủ theo quy định của Điều 1 và Điều 4 của hợp đồng này.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Bàn giao lại máy móc, thiết bị cho thuê đúng thời gian, số lượng như đã thoả thuận và đúng tình trạng chất lượng như khi nhận máy móc, thiết bị trừ hao mòn tự nhiên.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Nếu Bên A cố tình làm hư máy móc, thiết bị cho thuê thì hai bên cùng nhau tìm cách khắc phục, nếu không khắc phục được thì Bên A có nghĩa vụ bồi thường cho Bên B trên cơ sở chi phí sửa chữa thực tế theo thỏa thuận hoặc báo giá của đơn vị sửa chữa, được hai bên xác nhận.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Trường hợp làm hư hỏng hoặc mất máy, Bên A phải bồi thường theo giá thị trường của tài sản tại thời điểm xảy ra thiệt hại.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Không cho bên thứ ba thuê, mượn lại máy móc, thiết bị mà Bên B cho Bên A thuê trong thời hạn cho thuê, trừ khi có sự đồng ý bằng văn bản của Bên B.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Bên A có các quyền sau đây:',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '- Yêu cầu Bên B sửa chữa và bảo dưỡng định kì máy ảnh, thiết bị cho thuê trừ hư hỏng nhỏ, yêu cầu Bên B sửa chữa máy ảnh, thiết bị bị hư hỏng không do lỗi của Bên A.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Bên A có quyền đơn phương đình chỉ hợp đồng và yêu cầu Bên B bồi thường thiệt hại trong những trường hợp sau đây:',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '  - Sau 3 (ba) ngày làm việc như đã thoả thuận gia hạn mà Bên B vẫn không chuyển giao máy ảnh, thiết bị cho Bên A dẫn đến Bên A bị ảnh hưởng đến kế hoạch sử dụng trừ trường hợp bất khả kháng theo quy định của pháp luật.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle6({bool currentPolicy = false}) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 6. QUYỀN VÀ NGHĨA VỤ BÊN B:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Bên B có các nghĩa vụ sau đây:',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '- Giao máy ảnh, thiết bị cho thuê đúng loại và số lượng, đúng thời gian và địa điểm đã thoả thuận, đảm bảo máy ảnh, thiết bị còn nguyên vẹn, đạt tiêu chuẩn chất lượng như đã quy định tại hợp đồng này.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Xuất biên bản bàn giao cho Bên A mỗi khi giao máy móc, thiết bị cho thuê cho Bên A theo thoả thuận.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Chịu mọi trách nhiệm về tính sở hữu của máy ảnh, thiết bị cho thuê.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Bảo đảm quyền sử dụng máy ảnh, thiết bị ổn định, lâu dài cho Bên A theo đúng thời hạn đã thoả thuận.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Sửa chữa những hư hỏng, khuyết tật của máy móc, thiết bị cho thuê và bảo dưỡng định kỳ máy móc, thiết bị trừ những hư hỏng nhỏ.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Trường hợp Bên B phát hiện ra Bên A sử dụng máy móc, thiết bị thuê không đúng mục đích đã thoả thuận và công dụng của từng loại máy móc, thiết bị thì Bên B phải gửi thông báo bằng văn bản để nhắc nhở Bên A.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Bên B có các quyền sau đây:',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(
          '- Nhận tiền thuê đúng và đủ theo quy định của Điều 1 và Điều 4 của hợp đồng này.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Nhận lại máy ảnh, thiết bị cho thuê đúng thời gian, số lượng như đã thoả thuận và đúng tình trạng chất lượng như lúc ban đầu trừ hao mòn tự nhiên.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        if (!currentPolicy)
          pw.Text(
            '- Gia hạn thời hạn chuyển giao máy ảnh, thiết bị thuê nhưng không nhiều hơn 1 (một) ngày làm việc và phải có văn bản thông báo cho Bên A.',
            style: const pw.TextStyle(fontSize: 12),
          ),
        pw.Text(
          '- Yêu cầu Bên A sử dụng máy ảnh, thiết bị cho thuê đúng mục đích và công dụng.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Yêu cầu Bên A bồi thường thiệt hại theo thoả thuận nếu máy ảnh, thiết bị thuê bị hư hại do lỗi của Bên A, sau khi hai bên đã cùng nhau tìm cách khắc phục mà vẫn không thể khắc phục được thiệt hại.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle7() {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 7. HIỆU LỰC CỦA HỢP ĐỒNG:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Hợp đồng này có hiệu lực kể từ ngày hai bên ký tên.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Hợp đồng này hết hiệu lực trong các trường hợp sau:',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Hai bên đã hoàn tất mọi nghĩa vụ với nhau như thoả thuận.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Hai bên thỏa thuận chấm dứt hợp đồng trước thời hạn.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle8() {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 8. TRÁCH NHIỆM TÀI SẢN:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '- Hao mòn tự nhiên, trầy xước nhẹ không bị coi là vi phạm hợp đồng.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Trường hợp mất phụ kiện (pin, thẻ nhớ, sạc…), Bên A phải bồi thường theo giá thị trường tại thời điểm xảy ra thiệt hại.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Trường hợp mất máy ảnh hoặc hư hỏng không thể khắc phục, Bên A phải bồi thường theo giá trị thị trường của máy tại thời điểm xảy ra thiệt hại, không phụ thuộc vào số tiền đặt cọc.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '- Trường hợp Bên A chậm trả máy quá 24 giờ mà không có lý do chính đáng, Bên B có quyền tính thêm tiền thuê theo ngày.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildArticle9() {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(height: 8),
        pw.Text(
          'Điều 9. ĐIỀU KHOẢN CHUNG:',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
        ),
        pw.Text(
          '1. Hai bên cam kết thực hiện đúng các điều khoản của hợp đồng, trong quá trình thực hiện nếu có gì trở ngại, khó khăn, hai bên giải quyết, thương lượng trên tinh thần hợp tác cùng có lợi.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '2. Trường hợp có vấn đề tranh chấp mà các bên không tự thương lượng, giải quyết được thì một trong các bên được quyền yêu cầu Tòa án nhân dân huyện, tỉnh giải quyết. Quyết định hay bản án của Tòa án là phán quyền cuối cùng, các bên có nghĩa vụ chấp hành.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '3. Trong trường hợp hai bên hoặc một trong hai bên muốn chấm dứt hợp đồng trước hạn phải thông báo cho nhau trước 10 (mười) ngày và khi hai bên đã hoàn thành tất cả các nghĩa vụ trong hợp đồng, không còn nợ nhau thì hợp đồng này có thêm giá trị tự thanh lý.',
          style: const pw.TextStyle(fontSize: 12),
        ),
        pw.Text(
          '4. Hợp đồng được lập thành 02 (hai) bản tiếng Việt, mỗi bên giữ 01 (một) bản có giá trị pháp lý như nhau.',
          style: const pw.TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  pw.Widget _buildSignatures(
    ContractModel contract,
    Uint8List? signaturePngBytes,
    pw.MemoryImage? storeSignature,
  ) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'ĐẠI DIỆN BÊN THUÊ',
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              pw.Text(
                '(ký, ghi rõ họ tên)',
                style: const pw.TextStyle(fontSize: 12),
              ),
              pw.SizedBox(height: 8),
              pw.SizedBox(
                height: 120,
                child: pw.Center(
                  child:
                      signaturePngBytes != null
                          ? pw.Image(
                            pw.MemoryImage(signaturePngBytes),
                            width: 100,
                            height: 50,
                            fit: pw.BoxFit.contain,
                          )
                          : pw.SizedBox(),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                contract.lesseeName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 16),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'ĐẠI DIỆN BÊN CHO THUÊ',
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              pw.Text(
                '(ký, ghi rõ họ tên)',
                style: const pw.TextStyle(fontSize: 12),
              ),
              pw.SizedBox(height: 8),
              pw.SizedBox(
                height: 120,
                child: pw.Center(
                  child:
                      storeSignature != null
                          ? pw.Image(
                            storeSignature,
                            width: 150,
                            height: 120,
                            fit: pw.BoxFit.contain,
                          )
                          : pw.SizedBox(),
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                contract.lessorName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
