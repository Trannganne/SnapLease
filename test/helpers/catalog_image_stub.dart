import 'package:rentcam/features/catalog/data/catalog_repository.dart';

/// Non-image regression suites remain entirely offline. Image tests use a
/// separate fake HTTP adapter and real PNG decoding instead of this stub.
class NoModelImages extends CatalogRepository {
  @override
  Future<String?> getModelImage(String modelId) async => null;
}
