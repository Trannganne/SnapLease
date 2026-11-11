import 'package:rentcam/core/network/customer_error_message.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../data/contract_list_repository.dart';
import 'contract_list_event.dart';
import 'contract_list_state.dart';
import 'dart:async';
import '../../../../../core/storage/token_storage.dart';
import '../../../../notification/data/push_service.dart';

class ContractListBloc extends Bloc<ContractListEvent, ContractListState> {
  final ContractListRepository repository;
  final bool journal;
  int _request = 0;
  StreamSubscription<void>? _push;
  StreamSubscription<void>? _session;
  StreamSubscription<void>? _sessionStarting;

  ContractListBloc({required this.repository, this.journal = false})
    : super(const ContractListState()) {
    on<LoadContracts>(_onLoadContracts);
    on<ChangeContractStatusFilter>(_onChangeFilter);
    on<ContractSessionChanged>((event, emit) {
      emit(const ContractListState());
      if (!TokenStorage.isChanging) add(LoadContracts());
    });
    _push = PushService.instance.updates.stream.listen((_) {
      if (!isClosed) add(LoadContracts());
    });
    _session = TokenStorage.changes.listen((_) {
      ++_request;
      if (!isClosed) add(ContractSessionChanged());
    });
    _sessionStarting = TokenStorage.willChange.listen((_) {
      ++_request;
      if (!isClosed) add(ContractSessionChanged());
    });
  }

  Future<void> _onLoadContracts(
    LoadContracts event,
    Emitter<ContractListState> emit,
  ) async {
    if (TokenStorage.isChanging) return;
    final request = ++_request;
    emit(state.copyWith(status: ContractListStatus.loading));
    try {
      final snapshot = journal ? await repository.getJournal() : null;
      final contracts = snapshot?.contracts ?? await repository.getContracts();
      if (request != _request || emit.isDone) return;
      emit(
        state.copyWith(
          status: ContractListStatus.loaded,
          allContracts: contracts,
          journal: snapshot,
        ),
      );
    } catch (e) {
      if (request != _request || emit.isDone) return;
      emit(
        state.copyWith(
          status: ContractListStatus.error,
          errorMessage: customerErrorMessage(e),
        ),
      );
    }
  }

  @override
  Future<void> close() {
    ++_request;
    _push?.cancel();
    _session?.cancel();
    _sessionStarting?.cancel();
    return super.close();
  }

  void _onChangeFilter(
    ChangeContractStatusFilter event,
    Emitter<ContractListState> emit,
  ) {
    emit(state.copyWith(selectedFilter: event.status));
  }
}
