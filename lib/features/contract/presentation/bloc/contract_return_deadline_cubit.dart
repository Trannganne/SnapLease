import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../domain/models/contract_return_deadline.dart';

class ContractReturnDeadlineCubit extends Cubit<ReturnDeadlineWarning> {
  final ContractReturnDeadline deadline;
  final DateTime Function() clock;
  Timer? _timer;

  ContractReturnDeadlineCubit(this.deadline, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      super(ReturnDeadlineWarning.none) {
    refresh();
  }

  void refresh() {
    if (isClosed) return;
    _timer?.cancel();
    final now = clock();
    emit(deadline.warningAt(now));
    final delay = deadline.nextChangeAfter(now);
    if (delay != null) _timer = Timer(delay, refresh);
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
