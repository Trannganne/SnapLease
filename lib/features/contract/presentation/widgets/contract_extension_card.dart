import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/formatters/app_money_formatter.dart';
import '../../domain/models/contract_return_deadline.dart';
import '../../domain/models/extension_models.dart';
import 'contract_section_card.dart';

class ContractExtensionCard extends StatelessWidget {
  final ExtensionSummary extension;
  final DateTime effectiveReturn;
  final VoidCallback? onOpen;
  final VoidCallback? onViewPdf;
  final String openLabel;
  const ContractExtensionCard({
    super.key,
    required this.extension,
    required this.effectiveReturn,
    this.onOpen,
    this.onViewPdf,
    this.openLabel = 'Xem yêu cầu gia hạn',
  });

  String _date(DateTime value) => DateFormat('dd/MM/yyyy HH:mm').format(
    ContractReturnDeadline.rentalUtc(value).add(const Duration(hours: 7)),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final badge = switch (extension.status) {
      'DA_HIEU_LUC' || 'DA_XAC_NHAN' => 'Có hiệu lực',
      'CHO_KY' => 'Chờ ký',
      'CHO_XAC_NHAN' => 'Chờ duyệt',
      'TU_CHOI' => 'Từ chối',
      'HET_HAN_KY' || 'HET_HAN_XU_LY' || 'DA_HUY' || 'DONG_QUY_TRINH_CU' =>
        'Đã kết thúc',
      _ => 'Chưa xác định',
    };
    return ContractSectionCard(
      title: extension.label,
      icon:
          extension.isEffective
              ? Icons.verified_outlined
              : Icons.event_note_outlined,
      tint: extension.isEffective ? colors.primary.withValues(alpha: .04) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: AppText(
                badge,
                color: colors.onPrimaryContainer,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _info(context, 'Mã yêu cầu/phụ lục', extension.id),
          _info(
            context, 'Hạn trả hiện tại', _date(effectiveReturn), highlight: true,
          ),
          const Divider(height: 20),
          if (extension.isEffective && extension.previousReturn != null)
            _info(
              context, 'Ngày trả trước gia hạn', _date(extension.previousReturn!),
            ),
          if (extension.proposedReturn != null)
            _info(
              context,
              extension.isEffective ? 'Ngày trả sau gia hạn' : 'Hạn đề nghị',
              _date(extension.proposedReturn!),
            ),
          if (extension.fee != null)
            _info(
              context,
              extension.status == 'TU_CHOI'
                  ? 'Phí dự kiến (bị từ chối)'
                  : 'Phí gia hạn',
              const AppMoneyFormatter().format(extension.fee),
              highlight: true,
            ),
          if (extension.status == 'CHO_KY' && extension.signingDeadlineUtc != null)
            _info(
              context, 'Hạn ký',
              '${_date(extension.signingDeadlineUtc!)} (giờ Việt Nam)',
            ),
          if (extension.reason?.trim().isNotEmpty == true)
            _info(context, 'Lý do', extension.reason!.trim()),
          if (extension.notes?.trim().isNotEmpty == true &&
              extension.notes!.trim() != extension.reason?.trim())
            _info(context, 'Ghi chú', extension.notes!.trim()),
          if (onOpen != null ||
              (extension.isEffective &&
                  extension.id.isNotEmpty && onViewPdf != null)) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (extension.isEffective &&
                    extension.id.isNotEmpty && onViewPdf != null)
                  OutlinedButton.icon(
                    key: ValueKey('appendix-pdf-${extension.id}'),
                    onPressed: onViewPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: const Text('Xem phụ lục'),
                  ),
                if (onOpen != null)
                  TextButton(onPressed: onOpen, child: Text(openLabel)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _info(
    BuildContext context, String label, String value, {bool highlight = false}
  ) {
    final colors = Theme.of(context).colorScheme;
    final name = AppText(label, fontSize: 12, color: colors.onSurfaceVariant);
    final content = AppText(
      value,
      fontSize: 13,
      fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
      color: highlight ? colors.primary : colors.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 260 ||
              MediaQuery.textScalerOf(context).scale(13) > 17) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, const SizedBox(height: 4), content],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: name),
              const SizedBox(width: 12),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}
