import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../domain/entities/branch.dart';
import '../../../domain/entities/geo_coordinates.dart';
import '../domain/branch_repository.dart';
import '../data/branch_location_service.dart';
import '../data/mapbox_geocoding_service.dart';

class BranchState {
  final List<Branch> branches;
  final String? selectedId;
  final GeoCoordinates? location;
  final bool loading, locating, focusLocation, geocoding;
  final String? error, locationError;
  final Map<String, GeocodeStatus> geocodingFailures;
  const BranchState({
    this.branches = const [],
    this.selectedId,
    this.location,
    this.loading = false,
    this.locating = false,
    this.focusLocation = false,
    this.geocoding = false,
    this.error,
    this.locationError,
    this.geocodingFailures = const {},
  });

  String? get geocodingError {
    final failures = geocodingFailures.values;
    if (failures.contains(GeocodeStatus.unauthorized)) {
      return 'Dịch vụ xác định vị trí chưa được cấp quyền. Địa chỉ chi nhánh vẫn xem được.';
    }
    if (failures.contains(GeocodeStatus.failed)) {
      return 'Chưa xác định được vị trí do lỗi kết nối hoặc phản hồi dịch vụ. Địa chỉ chi nhánh vẫn xem được.';
    }
    if (failures.contains(GeocodeStatus.unreliable)) {
      return 'Một số địa chỉ chưa có kết quả vị trí đủ tin cậy để hiển thị trên bản đồ.';
    }
    if (failures.contains(GeocodeStatus.notFound)) {
      return 'Chưa tìm thấy vị trí cho một số địa chỉ chi nhánh trên bản đồ.';
    }
    return null;
  }

  Branch? get selected {
    for (final branch in branches) {
      if (branch.id == selectedId) return branch;
    }
    return null;
  }

  List<Branch> get ordered {
    final result = List<Branch>.of(branches);
    if (location != null) {
      result.sort((a, b) {
        final da =
            a.coordinates == null
                ? double.infinity
                : (a.isApproximate
                    ? 100000.0 + location!.distanceKmTo(a.coordinates!)
                    : location!.distanceKmTo(a.coordinates!));
        final db =
            b.coordinates == null
                ? double.infinity
                : (b.isApproximate
                    ? 100000.0 + location!.distanceKmTo(b.coordinates!)
                    : location!.distanceKmTo(b.coordinates!));
        final order = da.compareTo(db);
        return order == 0 ? a.name.compareTo(b.name) : order;
      });
    }
    return result;
  }
}

class BranchCubit extends Cubit<BranchState> {
  final BranchRepository repository;
  final BranchLocationService locationService;
  final BranchGeocoder? geocoder;
  int _loadGeneration = 0, _locationGeneration = 0;
  BranchCubit({
    required this.repository,
    required this.locationService,
    this.geocoder,
    String? selectedId,
  }) : super(BranchState(selectedId: selectedId));

  Future<void> load() async {
    final generation = ++_loadGeneration;
    emit(
      BranchState(
        branches: state.branches,
        selectedId: state.selectedId,
        location: state.location,
        loading: true,
      ),
    );
    try {
      final branches = await repository.getBranches();
      if (isClosed || generation != _loadGeneration) return;
      final loaded = List<Branch>.unmodifiable(branches);
      BranchMapDiagnostics.record({
        'event': 'backendBranches',
        'branchCount': loaded.length,
        'hasGeocoder': geocoder != null,
        'branches': [
          for (final branch in loaded)
            {
              'branchId': BranchMapDiagnostics.branchId(branch.id),
              'hasAddress': branch.address?.trim().isNotEmpty ?? false,
              'backendCoordinatesValid': branch.coordinates?.isValid ?? false,
            },
        ],
      });
      final needsGeocoding = geocoder != null && loaded.any(_needsGeocoding);
      emit(
        BranchState(
          branches: loaded,
          selectedId: state.selectedId,
          location: state.location,
          geocoding: needsGeocoding,
        ),
      );
      if (needsGeocoding) unawaited(_geocodeMissing(generation));
    } catch (_) {
      if (!isClosed && generation == _loadGeneration) {
        emit(
          BranchState(
            branches: state.branches,
            selectedId: state.selectedId,
            location: state.location,
            error: 'Không tải được chi nhánh. Vui lòng thử lại.',
          ),
        );
      }
    }
  }

  void select(String id) {
    if (!state.branches.any((branch) => branch.id == id)) return;
    emit(
      BranchState(
        branches: state.branches,
        selectedId: id,
        location: state.location,
        geocoding: state.geocoding,
        geocodingFailures: state.geocodingFailures,
      ),
    );
  }

  // Called only by explicit location/nearest buttons, never by load/build.
  Future<void> locate({required bool nearest}) async {
    if (state.locating || state.loading) return;
    final generation = ++_locationGeneration;
    emit(
      BranchState(
        branches: state.branches,
        selectedId: state.selectedId,
        location: state.location,
        geocoding: state.geocoding,
        geocodingFailures: state.geocodingFailures,
        locating: true,
      ),
    );
    try {
      final position = await locationService.current();
      if (isClosed || generation != _locationGeneration) return;
      String? selectedId = state.selectedId;
      String? error;
      if (nearest) {
        final verified =
            state.branches
                .where((b) => b.coordinates != null && !b.isApproximate)
                .toList()
              ..sort(
                (a, b) => position
                    .distanceKmTo(a.coordinates!)
                    .compareTo(position.distanceKmTo(b.coordinates!)),
              );
        if (verified.isNotEmpty) {
          selectedId = verified.first.id;
        } else {
          final hasApprox = state.branches.any(
            (b) => b.coordinates != null && b.isApproximate,
          );
          if (hasApprox) {
            error =
                'Chưa thể xác định chi nhánh gần nhất do vị trí hiện tại chỉ là ước lượng theo tên đường.';
          } else {
            error = 'Các chi nhánh chưa có tọa độ để tìm gần nhất.';
          }
        }
      }
      emit(
        BranchState(
          branches: state.branches,
          selectedId: selectedId,
          location: position,
          focusLocation: !nearest,
          geocoding: state.geocoding,
          geocodingFailures: state.geocodingFailures,
          locationError: error,
        ),
      );
    } catch (error) {
      if (!isClosed && generation == _locationGeneration) {
        emit(
          BranchState(
            branches: state.branches,
            selectedId: state.selectedId,
            location: state.location,
            geocoding: state.geocoding,
            geocodingFailures: state.geocodingFailures,
            locationError:
                error is LocationFailure
                    ? error.message
                    : 'Không lấy được vị trí. Bạn vẫn xem được chi nhánh.',
          ),
        );
      }
    }
  }

  bool _needsGeocoding(Branch branch) =>
      branch.coordinates == null &&
      (branch.address?.trim().isNotEmpty ?? false);

  BranchState _next({
    List<Branch>? branches,
    bool? geocoding,
    Map<String, GeocodeStatus>? geocodingFailures,
  }) => BranchState(
    branches: branches ?? state.branches,
    selectedId: state.selectedId,
    location: state.location,
    loading: state.loading,
    locating: state.locating,
    focusLocation: state.focusLocation,
    geocoding: geocoding ?? state.geocoding,
    error: state.error,
    locationError: state.locationError,
    geocodingFailures: geocodingFailures ?? state.geocodingFailures,
  );

  // Temporary Geocoding: results only live in the current state (session).
  // Runs once per load(), sequentially, and is cancelled by a newer load()
  // or by close(). Unreliable results are never turned into markers.
  Future<void> _geocodeMissing(int generation) async {
    final service = geocoder;
    if (service == null) return;
    final pending = [
      for (final branch in state.branches)
        if (_needsGeocoding(branch)) branch.id,
    ];
    for (final id in pending) {
      if (isClosed || generation != _loadGeneration) return;
      Branch? branch;
      for (final candidate in state.branches) {
        if (candidate.id == id) branch = candidate;
      }
      if (branch == null || !_needsGeocoding(branch)) continue;
      GeocodeResult result;
      try {
        result = await service.geocode(branch.address!, branchId: id);
      } catch (_) {
        result = const GeocodeResult(GeocodeStatus.failed);
      }
      if (isClosed || generation != _loadGeneration) return;
      final found = result.coordinates;
      BranchMapDiagnostics.record({
        'event': 'geocodeResult',
        'branchId': BranchMapDiagnostics.branchId(id),
        'status': result.status.name,
        'hasValidCoordinates': found?.isValid ?? false,
        'approximate': result.isApproximate,
        'overlapsAnotherBranch':
            found != null && found.isValid && _overlaps(found, id),
      });
      if (result.status == GeocodeStatus.found &&
          found != null &&
          found.isValid &&
          !_overlaps(found, id)) {
        emit(
          _next(
            branches: List.unmodifiable([
              for (final b in state.branches)
                b.id == id
                    ? b.copyWith(
                      coordinates: found,
                      isApproximate: result.isApproximate,
                    )
                    : b,
            ]),
          ),
        );
      } else {
        emit(
          _next(
            geocodingFailures: Map.unmodifiable({
              ...state.geocodingFailures,
              id:
                  result.status == GeocodeStatus.found
                      ? GeocodeStatus.unreliable
                      : result.status,
            }),
          ),
        );
      }
      if (result.status == GeocodeStatus.unauthorized) break;
    }
    if (isClosed || generation != _loadGeneration) return;
    emit(_next(geocoding: false));
  }

  // Two branches must never share one marker position (~5 m tolerance).
  bool _overlaps(GeoCoordinates found, String id) => state.branches.any(
    (b) =>
        b.id != id &&
        b.coordinates != null &&
        b.coordinates!.distanceKmTo(found) < 0.005,
  );

  @override
  Future<void> close() {
    _loadGeneration++;
    _locationGeneration++;
    return super.close();
  }
}
