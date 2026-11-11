import 'package:flutter/material.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/formatters/app_money_formatter.dart';
import '../../../../core/widgets/app_text.dart';
import '../../domain/models/contract_cancellation_summary.dart';
import '../../services/contract_pdf_service.dart';
import 'contract_section_card.dart';

class CancellationAmounts extends StatelessWidget {
  final CancellationReconciliation reconciliation;
  const CancellationAmounts({super.key, required this.reconciliation});

  @override
  Widget build(BuildContext context) {
    const money = AppMoneyFormatter();
    const fields = {
      'tienCocDaThuKhiHuy': 'Tiền cọc đã thu',
      'tienThueDaThuKhiHuy': 'Tiền thuê đã thu',
      'tienThuThuaDaThuKhiHuy': 'Tiền thu thừa đã thu',
      'tienKhauTruHuy': 'Tiền khấu trừ hủy',
      'tienCocPhaiHoanKhiHuy': 'Cọc phải hoàn',
      'tienThuePhaiHoanKhiHuy': 'Tiền thuê phải hoàn',
      'tienThuThuaPhaiHoanKhiHuy': 'Tiền thu thừa phải hoàn',
    };
    final rate = reconciliation.deductionRate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ContractInfoTile(
          label: 'Tỷ lệ khấu trừ theo backend',
          value:
              rate == null
                  ? 'Chưa xác định'
                  : '${(rate * 100).toStringAsFixed(0)}%',
          icon: Icons.percent_rounded,
        ),
        for (final field in fields.entries) ...[
          const SizedBox(height: AppSizes.spacingS),
          ContractInfoTile(
            label: field.value,
            value: money.format(reconciliation.amount(field.key)),
            icon: Icons.payments_outlined,
          ),
        ],
      ],
    );
  }
}

class ContractCancellationCard extends StatelessWidget {
  final ContractModel contract;
  const ContractCancellationCard({super.key, required this.contract});

  @override
  Widget build(BuildContext context) {
    const money = AppMoneyFormatter();
    final reconciliation = contract.cancellationReconciliation;
    return ContractSectionCard(
      key: const ValueKey('contract-cancellation-reconciliation'),
      title: 'Đối soát / Quyết toán hủy hợp đồng',
      icon: Icons.receipt_long_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reconciliation != null)
            CancellationAmounts(reconciliation: reconciliation)
          else
            const AppText(
              'Backend chưa có dữ liệu đối soát hủy. Hợp đồng hủy trước ký có thể không có hồ sơ đối soát riêng.',
              fontSize: 13,
            ),
          const SizedBox(height: AppSizes.spacingM),
          const AppText(
            'Khoản phải hoàn theo đối soát chưa đồng nghĩa tiền đã được chuyển hoàn.',
            fontSize: 13,
          ),
          const SizedBox(height: AppSizes.spacingM),
          const AppText('Giao dịch hoàn tiền', fontWeight: FontWeight.w600),
          if (contract.cancellationRefunds.isEmpty) ...[
            const SizedBox(height: AppSizes.spacingS),
            const AppText(
              'Chưa có giao dịch hoàn tiền được backend ghi nhận.',
              fontSize: 13,
            ),
          ],
          for (final refund in contract.cancellationRefunds) ...[
            const SizedBox(height: AppSizes.spacingS),
            ContractInfoTile(
              label: switch (refund['loaiThanhToan']) {
                'HOAN_COC' => 'Hoàn tiền cọc',
                'HOAN_TIEN_THUE' => 'Hoàn tiền thuê',
                'HOAN_THU_THUA' => 'Hoàn tiền thu thừa',
                _ => 'Khoản hoàn tiền',
              },
              value:
                  '${money.format(refund['soTien'] is num && (refund['soTien'] as num) >= 0 ? refund['soTien'] as num : null)}\n${switch (refund['trangThai']) {
                    'DA_HOAN' => 'Đã ghi nhận hoàn thực tế',
                    'CHO_THANH_TOAN' => 'Đang chờ hoàn',
                    'THAT_BAI' => 'Hoàn tiền thất bại',
                    _ => 'Đang theo dõi, chưa xác nhận hoàn',
                  }}',
              icon:
                  refund['trangThai'] == 'DA_HOAN'
                      ? Icons.check_circle_outline
                      : Icons.schedule_outlined,
            ),
          ],
        ],
      ),
    );
  }
}
