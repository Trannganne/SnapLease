import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/storage/token_storage.dart';
import '../data/rental_activity_repository.dart';
import '../domain/rental_activity.dart';

class RentalActivityState {
  const RentalActivityState({
    this.loading = false,
    this.error,
    this.entries = const [],
  });
  final bool loading;
  final String? error;
  final List<RentalActivityEntry> entries;
}

class RentalActivityCubit extends Cubit<RentalActivityState> {
  RentalActivityCubit(this.kind, this.repository)
    : super(const RentalActivityState()) {
    _willChange = TokenStorage.willChange.listen((_) {
      ++_request;
      if (!isClosed) emit(const RentalActivityState());
    });
    _changes = TokenStorage.changes.listen((_) => scheduleMicrotask(load));
  }
  final RentalActivityKind kind;
  final RentalActivityRepository repository;
  late final StreamSubscription<void> _willChange;
  late final StreamSubscription<void> _changes;
  int _request = 0;

  Future<void> load() async {
    if (isClosed || TokenStorage.isChanging) return;
    final request = ++_request;
    final generation = TokenStorage.generation;
    bool current() =>
        !isClosed &&
        request == _request &&
        generation == TokenStorage.generation &&
        !TokenStorage.isChanging;
    emit(const RentalActivityState(loading: true));
    try {
      final contracts = await repository.load(kind);
      if (!current()) return;
      emit(
        RentalActivityState(
          entries: rentalActivityEntries(kind, contracts, DateTime.now()),
        ),
      );
    } catch (_) {
      if (current()) {
        emit(
          const RentalActivityState(
            error: 'Chưa tải được dữ liệu. Vui lòng thử lại.',
          ),
        );
      }
    }
  }

  @override
  Future<void> close() async {
    ++_request;
    await _willChange.cancel();
    await _changes.cancel();
    return super.close();
  }
}
