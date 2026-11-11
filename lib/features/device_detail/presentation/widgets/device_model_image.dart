import 'package:flutter/material.dart';
import '../../../../core/widgets/app_image.dart';
import '../../../catalog/data/catalog_repository.dart';

/// Optional catalog decoration, independent of contract/payment state.
class DeviceModelImage extends StatefulWidget {
  final String modelId;
  final String? imageUrl;
  final CatalogRepository? repository;
  final double width, height, iconSize;
  final BoxFit fit;
  final BorderRadius borderRadius;
  const DeviceModelImage({
    super.key,
    required this.modelId,
    this.imageUrl,
    this.repository,
    required this.width,
    required this.height,
    this.iconSize = 28,
    this.fit = BoxFit.cover,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  @override
  State<DeviceModelImage> createState() => _DeviceModelImageState();
}

class _DeviceModelImageState extends State<DeviceModelImage> {
  late Future<String?> _image;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeviceModelImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modelId != widget.modelId ||
        oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.repository != widget.repository) {
      _load();
    }
  }

  void _load() {
    final supplied = widget.imageUrl?.trim();
    _image =
        supplied?.isNotEmpty == true
            ? Future.value(supplied)
            : (widget.repository ?? CatalogRepository()).getModelImage(
              widget.modelId,
            );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final loading = Center(
      key: ValueKey('model-image-loading:${widget.modelId}'),
      child: SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
      ),
    );
    final missing = Center(
      key: ValueKey('model-image-placeholder:${widget.modelId}'),
      child: Icon(
        Icons.camera_alt_outlined,
        size: widget.iconSize,
        color: colors.primary,
      ),
    );
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: FutureBuilder<String?>(
          future: _image,
          builder: (context, snapshot) {
            // A reused element must not show the previous model while loading.
            if (snapshot.connectionState != ConnectionState.done) {
              return loading;
            }
            return AppImage(
              imageUrl: snapshot.data ?? '',
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              placeholder: missing,
              loading: loading,
            );
          },
        ),
      ),
    );
  }
}
