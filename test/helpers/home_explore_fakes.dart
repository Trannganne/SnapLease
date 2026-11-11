import 'package:dio/dio.dart';
import 'package:rentcam/domain/entities/brand.dart';
import 'package:rentcam/domain/entities/branch.dart';
import 'package:rentcam/domain/entities/category.dart';
import 'package:rentcam/domain/entities/product.dart';
import 'package:rentcam/features/catalog/data/catalog_repository.dart';

Product sampleProduct({String id = 'OFFLINE_CAMERA', String? name}) => Product(
  id: id,
  name: name ?? 'Máy ảnh kiểm thử với tên dài để kiểm tra bố cục thiết bị',
  image: 'assets/images/camera.png',
  rating: 4.8,
  reviewCount: 23,
  pricePerDay: '1.250.000đ/ngày',
  available: true,
  category: 'Máy ảnh',
  branchIds: ['OFFLINE_BRANCH'],
);

class ExploreCatalogFake extends CatalogRepository {
  final requests =
      <
        ({
          String? keyword,
          String? category,
          String? brand,
          String? branch,
          int page,
        })
      >[];
  bool fail = false;
  Future<Map<String, dynamic>> Function(int index)? reply;
  @override
  Future<List<Brand>> getBrands() async => const [
    Brand(id: 'OFFLINE_BRAND', name: 'Thương hiệu mẫu'),
  ];
  @override
  Future<List<Branch>> getBranches() async => const [
    Branch(
      id: 'OFFLINE_BRANCH',
      name: 'Chi nhánh kiểm thử',
      address: 'Địa chỉ mẫu',
    ),
  ];
  @override
  Future<List<DeviceCategory>> getCategories() async => List.generate(
    6,
    (i) => DeviceCategory(
      id: 'CATEGORY_$i',
      name:
          [
            'Máy ảnh',
            'Ống kính',
            'Thiết bị quay',
            'Ánh sáng',
            'Âm thanh',
            'Phụ kiện',
          ][i],
      subtitle: '',
      iconPath: 'assets/images/camera.png',
    ),
  );
  @override
  Future<Map<String, dynamic>> getProducts({
    String? keyword,
    String? categoryId,
    String? branchId,
    String? brandId,
    int page = 1,
    int pageSize = 20,
    CancelToken? cancelToken,
  }) async {
    requests.add((
      keyword: keyword,
      category: categoryId,
      brand: brandId,
      branch: branchId,
      page: page,
    ));
    if (fail) throw StateError('Offline failure');
    if (reply != null) return reply!(requests.length - 1);
    return {
      'tongSo': 2,
      'products': [
        sampleProduct(id: '${categoryId ?? 'ALL'}_A'),
        sampleProduct(id: '${categoryId ?? 'ALL'}_B'),
      ],
    };
  }
}
