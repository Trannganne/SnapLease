import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/formatters/app_money_formatter.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../device_detail/presentation/widgets/device_model_image.dart';
import '../../data/repositories/contract_repository.dart';
import '../../domain/models/handover_models.dart';
import '../../services/contract_pdf_service.dart';
import 'contract_handover_card.dart';

/// Detail-page presentation only. Tracking keeps its existing handover widget.
class ContractRentalDevicesSection extends StatelessWidget {
  final ContractModel contract;
  final ContractRepository? repository;
  final CatalogRepository? imageRepository;
  const ContractRentalDevicesSection({
    super.key,
    required this.contract,
    this.repository,
    this.imageRepository,
  });

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<BookedContractDevice>>{};
    for (final booked in contract.bookedDevices) {
      groups.putIfAbsent(booked.modelId, () => []).add(booked);
    }
    for (final device in contract.assignedDevices) {
      groups.putIfAbsent(device.modelId, () => []);
    }
    final colors = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('contract-rental-devices'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              flex: 3,
              child: AppText(
                'Thiết bị thuê và bàn giao',
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: AppText(
                '${groups.length} dòng máy',
                fontSize: 12,
                color: colors.primary,
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
        if (groups.isEmpty) ...[
          const SizedBox(height: 12),
          const AppText('Chưa có thông tin dòng máy đặt thuê.'),
        ],
        for (final group in groups.entries) ...[
          const SizedBox(height: 12),
          _RentalModelCard(
            key: ValueKey('contract-device-model:${group.key}'),
            modelId: group.key,
            booked: group.value,
            assigned:
                contract.assignedDevices
                    .where((d) => d.modelId == group.key)
                    .toList(),
            contract: contract,
            repository: repository,
            imageRepository: imageRepository,
            imageUrl: group.value
                .map((row) => row.imageUrl)
                .firstWhere(
                  (url) => url?.trim().isNotEmpty == true,
                  orElse:
                      () => groups.length == 1 ? contract.deviceImageUrl : null,
                ),
          ),
        ],
      ],
    );
  }
}

class _RentalModelCard extends StatelessWidget {
  final String modelId;
  final List<BookedContractDevice> booked;
  final List<AssignedContractDevice> assigned;
  final ContractModel contract;
  final ContractRepository? repository;
  final String? imageUrl;
  final CatalogRepository? imageRepository;
  const _RentalModelCard({
    super.key,
    required this.modelId,
    required this.booked,
    required this.assigned,
    required this.contract,
    this.repository,
    this.imageUrl,
    this.imageRepository,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final format = DateFormat('HH:mm • dd/MM/yyyy');
    const money = AppMoneyFormatter();
    final quantity = booked.fold<int>(0, (sum, row) => sum + row.quantity);
    // A cancelled/unknown contract does not establish whether delivery happened.
    final beforeHandover = [
      'CHO_KY',
      'DA_KY',
      'CHO_BAN_GIAO',
    ].contains(contract.status);
    final deliveredStatus = [
      'DANG_THUE',
      'CHO_HOAN_TRA',
      'HOAN_THANH',
    ].contains(contract.status);
    String missing(String kind, AssignedContractDevice device) =>
        beforeHandover && device.handedOverAt == null
            ? 'Chưa bàn giao'
            : 'Chưa có thông tin $kind';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppSizes.borderRadius * 1.5),
        border: Border.all(color: colors.outline.withValues(alpha: .45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DevicePhoto(
                  key: ValueKey('contract-device-photo:$modelId'),
                  modelId: modelId,
                  repository: imageRepository,
                  url: imageUrl,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        booked.isEmpty ? modelId : booked.first.name,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                      const SizedBox(height: 8),
                      _Badge(
                        booked.isEmpty
                            ? 'Chưa có thông tin số lượng thuê'
                            : 'Số lượng thuê: $quantity',
                        icon: Icons.camera_alt_outlined,
                      ),
                      for (final row in booked) ...[
                        if (booked.length > 1) ...[
                          const SizedBox(height: 8),
                          AppText(
                            'Dòng thuê • Số lượng: ${row.quantity}',
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                        if (row.hasPromotion) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              AppText(
                                '${money.format(row.priceBeforePromotion)} / ngày',
                                style: TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: colors.onSurfaceVariant,
                                  fontSize: 12,
                                ),
                              ),
                              AppText(
                                'Giảm ${NumberFormat('0.##', 'vi_VN').format(row.promotionPercent)}%',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          AppText(
                            '${money.format(row.priceAfterPromotion)} / ngày',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                          const SizedBox(height: 4),
                          AppText(
                            'Giảm cho dòng thuê: ${money.format(row.promotionDiscount)}',
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ] else if (row.priceAfterPromotion != null ||
                            row.pricePerDay != null) ...[
                          const SizedBox(height: 8),
                          AppText(
                            '${money.format(row.priceAfterPromotion ?? row.pricePerDay)} / ngày',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ],
                        if (row.rentalTotal != null) ...[
                          const SizedBox(height: 4),
                          AppText(
                            'Tiền thuê dòng: ${money.format(row.rentalTotal)}',
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .045),
              borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in booked)
                  if (row.start != null && row.end != null)
                    _DetailLine(
                      Icons.date_range_outlined,
                      'Thuê: ${format.format(row.start!)} → ${format.format(row.end!)}',
                    ),
                _DetailLine(
                  Icons.event_available_outlined,
                  'Nhận dự kiến: ${format.format(contract.pickupDate)}',
                ),
                _DetailLine(
                  Icons.event_outlined,
                  'Hạn trả: ${format.format(contract.effectiveReturnDate)}',
                ),
                _DetailLine(
                  Icons.storefront_outlined,
                  'Chi nhánh: ${contract.branchName}',
                ),
                if (contract.lessorAddress.isNotEmpty)
                  _DetailLine(Icons.place_outlined, contract.lessorAddress),
              ],
            ),
          ),
          Padding(
            key: ValueKey('contract-device-handover:$modelId'),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(
                      child: AppText(
                        'Gán thiết bị & bàn giao',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: _Badge(
                        booked.isEmpty
                            ? 'Đã gán ${assigned.length} thiết bị'
                            : 'Đã gán ${assigned.length}/$quantity thiết bị',
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                  ],
                ),
                if (assigned.isEmpty) ...[
                  const SizedBox(height: 12),
                  const _Badge(
                    'Chưa gán thiết bị',
                    icon: Icons.hourglass_empty,
                  ),
                ],
                for (final device in assigned) ...[
                  const Divider(height: 24),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppText(
                        'Serial: ${device.serial?.trim().isNotEmpty == true ? device.serial : 'Chưa có thông tin serial'}',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      _Badge(
                        device.handedOverAt != null
                            ? 'Đã bàn giao'
                            : deliveredStatus
                            ? 'Thiếu thông tin bàn giao'
                            : contract.status == 'CHO_BAN_GIAO'
                            ? 'Chờ bàn giao'
                            : beforeHandover
                            ? 'Chưa bàn giao'
                            : 'Chưa có thông tin bàn giao',
                        icon:
                            device.handedOverAt != null
                                ? Icons.fact_check_outlined
                                : Icons.schedule_outlined,
                      ),
                    ],
                  ),
                  if (device.deviceId.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    AppText(
                      'Mã thiết bị: ${device.deviceId}',
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                  const SizedBox(height: 8),
                  AppText(
                    'Tình trạng giao: ${device.handoverCondition?.trim().isNotEmpty == true ? device.handoverCondition : missing('tình trạng giao', device)}',
                    fontSize: 13,
                  ),
                  const SizedBox(height: 4),
                  AppText(
                    'Giao thực tế: ${device.handedOverAt == null ? missing('ngày giao thực tế', device) : format.format(device.handedOverAt!)}',
                    fontSize: 13,
                  ),
                  if (device.returnedAt != null) ...[
                    const SizedBox(height: 4),
                    AppText(
                      'Trả thực tế: ${format.format(device.returnedAt!)}',
                      fontSize: 13,
                    ),
                  ],
                  if (device.images.any(
                    (image) => image.type == 'BAN_GIAO' && image.url.isNotEmpty,
                  )) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final image in device.images.where(
                          (image) =>
                              image.type == 'BAN_GIAO' && image.url.isNotEmpty,
                        ))
                          HandoverThumbnail(
                            key: ValueKey('${device.detailId}:${image.url}'),
                            image: image,
                            repository: repository,
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DevicePhoto extends StatelessWidget {
  final String? url;
  final String modelId;
  final CatalogRepository? repository;
  const _DevicePhoto({
    super.key,
    this.url,
    required this.modelId,
    this.repository,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 72,
      height: 80,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(AppSizes.borderRadius),
      ),
      child: DeviceModelImage(
        modelId: modelId,
        imageUrl: url,
        repository: repository,
        width: 72,
        height: 80,
        iconSize: 32,
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final IconData icon;
  const _Badge(this.label, {required this.icon});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: .065),
        borderRadius: BorderRadius.circular(AppSizes.borderRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: colors.primary),
          const SizedBox(width: 6),
          Flexible(
            child: AppText(
              label,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  final IconData icon;
  final String text;
  const _DetailLine(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: AppText(
            text,
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
