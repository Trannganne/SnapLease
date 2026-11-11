import 'package:equatable/equatable.dart';

abstract class ExploreEvent extends Equatable {
  const ExploreEvent();

  @override
  List<Object?> get props => [];
}

class ExploreCriteriaChanged extends ExploreEvent {
  static const _unchanged = Object();
  final String? keyword;
  final Object? _categoryId;
  final Object? _brandId;
  final Object? _branchId;
  bool get changesCategory => !identical(_categoryId, _unchanged);
  bool get changesBrand => !identical(_brandId, _unchanged);
  bool get changesBranch => !identical(_branchId, _unchanged);
  String? get categoryId => changesCategory ? _categoryId as String? : null;
  String? get brandId => changesBrand ? _brandId as String? : null;
  String? get branchId => changesBranch ? _branchId as String? : null;

  const ExploreCriteriaChanged({
    this.keyword,
    Object? categoryId = _unchanged,
    Object? brandId = _unchanged,
    Object? branchId = _unchanged,
  }) : _categoryId = categoryId,
       _brandId = brandId,
       _branchId = branchId;

  @override
  List<Object?> get props => [keyword, _categoryId, _brandId, _branchId];
}

class ExploreLoadMore extends ExploreEvent {}

class ExploreRetry extends ExploreEvent {}
