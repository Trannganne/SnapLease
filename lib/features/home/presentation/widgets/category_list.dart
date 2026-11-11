import 'package:flutter/material.dart';
import '../../../../domain/entities/category.dart';

class CategoryList extends StatelessWidget {
  const CategoryList({
    super.key,
    required this.categories,
    this.selectedId,
    this.onSelected,
  });
  final List<DeviceCategory> categories;
  final String? selectedId;
  final ValueChanged<String?>? onSelected;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget item(String? id, String name, String? image) => Padding(
      padding: const EdgeInsets.only(right: 10),
      child: ChoiceChip(
        key: ValueKey('category-${id ?? 'all'}'),
        selected: selectedId == id,
        onSelected: (_) => onSelected?.call(id),
        showCheckmark: false,
        selectedColor: colors.primary.withValues(alpha: .10),
        backgroundColor: colors.surface,
        side: BorderSide(
          color: selectedId == id ? colors.primary : colors.outline,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        avatar:
            image == null
                ? Icon(Icons.grid_view_rounded, size: 20, color: colors.primary)
                : Image.asset(
                  image,
                  width: 24,
                  height: 24,
                  fit: BoxFit.contain,
                  errorBuilder:
                      (_, _, _) => Icon(
                        Icons.camera_alt_outlined,
                        color: colors.primary,
                        size: 20,
                      ),
                ),
        label: Text(
          name,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selectedId == id ? FontWeight.w700 : FontWeight.w500,
            color: selectedId == id ? colors.primary : colors.onSurface,
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      key: const ValueKey('explore-categories'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          item(null, 'Tất cả', null),
          for (final category in categories)
            item(category.id, category.name, category.iconPath),
        ],
      ),
    );
  }
}
