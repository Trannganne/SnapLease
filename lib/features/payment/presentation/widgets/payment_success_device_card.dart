import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../contract/domain/models/handover_models.dart';
import '../../../contract/services/contract_pdf_service.dart';
import '../../../device_detail/presentation/widgets/device_model_image.dart';

/// The existing success-page device section, with a catalog image per model.
class PaymentSuccessDeviceCard extends StatelessWidget {
  final ContractModel contract;
  final CatalogRepository? imageRepository;
  const PaymentSuccessDeviceCard({
    super.key,
    required this.contract,
    this.imageRepository,
  });

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<BookedContractDevice>>{};
    for (final row in contract.bookedDevices) {
      groups.putIfAbsent(row.modelId, () => []).add(row);
    }
    final assignedIds =
        contract.assignedDevices
            .map((d) => d.modelId)
            .where((id) => id.isNotEmpty)
            .toSet();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.camera_alt_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: AppText(
                  'Thông tin thiết bị',
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (groups.isEmpty)
            _deviceRow(
              context,
              modelId: assignedIds.length == 1 ? assignedIds.single : '',
              name: contract.deviceName,
              subtitle: contract.deviceModel,
              quantity: contract.quantity,
              imageUrl: assignedIds.length > 1 ? null : contract.deviceImageUrl,
              modelIds:
                  assignedIds.length > 1 ? assignedIds.toList() : const [],
            )
          else
            for (final group in groups.entries) ...[
              if (group.key != groups.keys.first) const SizedBox(height: 12),
              _deviceRow(
                context,
                modelId: group.key,
                name: group.value.first.name,
                subtitle:
                    groups.length == 1
                        ? contract.deviceModel
                        : group.value.first.name,
                quantity: group.value.fold<int>(
                  0,
                  (sum, row) => sum + row.quantity,
                ),
                imageUrl: group.value
                    .map((row) => row.imageUrl)
                    .firstWhere(
                      (url) => url?.trim().isNotEmpty == true,
                      orElse:
                          () =>
                              groups.length == 1
                                  ? contract.deviceImageUrl
                                  : null,
                    ),
              ),
            ],
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  context,
                  'Ngày nhận',
                  DateFormat('dd/MM/yyyy').format(contract.pickupDate),
                ),
              ),
              Expanded(
                child: _field(
                  context,
                  'Thời gian',
                  DateFormat('HH:mm').format(contract.pickupDate),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _field(context, 'Chi nhánh', contract.branchName),
        ],
      ),
    );
  }

  Widget _deviceRow(
    BuildContext context, {
    required String modelId,
    required String name,
    required String subtitle,
    required int quantity,
    String? imageUrl,
    List<String> modelIds = const [],
  }) => Row(
    key: ValueKey('payment-device-model:$modelId'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (modelIds.isNotEmpty)
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in modelIds) ...[
              if (id != modelIds.first) const SizedBox(height: 8),
              _photo(id, null),
            ],
          ],
        )
      else
        _photo(modelId, imageUrl),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppText(name, fontWeight: FontWeight.bold, fontSize: 14),
            const SizedBox(height: 4),
            AppText(
              subtitle,
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 4),
            AppText(
              'Số lượng: $quantity',
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    ],
  );

  Widget _photo(String modelId, String? imageUrl) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: Colors.grey.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(8),
    ),
    child: DeviceModelImage(
      modelId: modelId,
      imageUrl: imageUrl,
      repository: imageRepository,
      width: 48,
      height: 48,
    ),
  );

  Widget _field(BuildContext context, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AppText(
        label,
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(height: 4),
      AppText(value, fontWeight: FontWeight.bold, fontSize: 14),
    ],
  );
}
