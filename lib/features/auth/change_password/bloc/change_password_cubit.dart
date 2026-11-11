import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/storage/token_storage.dart';
import '../../data/auth_repository.dart';
import '../../shared/auth_validation.dart';

enum ChangePasswordStatus { idle, loading, success, loginRequired, failure }

class ChangePasswordState {
  final ChangePasswordStatus status;
  final String? currentPasswordError,
      newPasswordError,
      confirmationError,
      message;
  const ChangePasswordState({
    this.status = ChangePasswordStatus.idle,
    this.currentPasswordError,
    this.newPasswordError,
    this.confirmationError,
    this.message,
  });
  bool get loading => status == ChangePasswordStatus.loading;
}

class ChangePasswordCubit extends Cubit<ChangePasswordState> {
  final AuthRepository _repository;
  bool _running = false;
  ChangePasswordCubit({AuthRepository? repository})
    : _repository = repository ?? AuthRepository(),
      super(const ChangePasswordState());

  void clearErrors() {
    if (!_running && !isClosed) emit(const ChangePasswordState());
  }

  Future<void> submit(
    String current,
    String password,
    String confirmation,
  ) async {
    if (_running ||
        isClosed ||
        state.status == ChangePasswordStatus.success ||
        state.status == ChangePasswordStatus.loginRequired) {
      return;
    }
    final currentError =
        current.isEmpty ? 'Vui lòng nhập mật khẩu hiện tại.' : null;
    final passwordError = AuthValidation.passwordError(password);
    final confirmationError =
        confirmation.isEmpty
            ? 'Vui lòng xác nhận mật khẩu mới.'
            : confirmation != password
            ? 'Mật khẩu xác nhận chưa trùng khớp.'
            : null;
    if (currentError != null ||
        passwordError != null ||
        confirmationError != null) {
      emit(
        ChangePasswordState(
          currentPasswordError: currentError,
          newPasswordError: passwordError,
          confirmationError: confirmationError,
        ),
      );
      return;
    }
    _running = true;
    final generation = TokenStorage.generation;
    emit(const ChangePasswordState(status: ChangePasswordStatus.loading));
    try {
      await _repository.changePassword(
        currentPassword: current,
        newPassword: password,
      );
      // A response belonging to an older session cannot clear a newer login.
      if (generation != TokenStorage.generation) return;
      await _logout();
      if (!isClosed) {
        emit(const ChangePasswordState(status: ChangePasswordStatus.success));
      }
    } on ChangePasswordFailure catch (failure) {
      if (failure.authenticationRequired) {
        if (generation == TokenStorage.generation) await _logout();
        if (!isClosed && await TokenStorage.getToken() == null) {
          emit(
            const ChangePasswordState(
              status: ChangePasswordStatus.loginRequired,
            ),
          );
        }
      } else if (!isClosed && generation == TokenStorage.generation) {
        emit(
          ChangePasswordState(
            status: ChangePasswordStatus.failure,
            currentPasswordError:
                failure.currentPasswordError ? failure.message : null,
            message: failure.currentPasswordError ? null : failure.message,
          ),
        );
      }
    } catch (_) {
      if (!isClosed && generation == TokenStorage.generation) {
        emit(
          const ChangePasswordState(
            status: ChangePasswordStatus.failure,
            message: 'Không thể hoàn tất thao tác. Vui lòng thử lại.',
          ),
        );
      }
    } finally {
      _running = false;
      if (!isClosed && state.loading) {
        emit(
          const ChangePasswordState(
            status: ChangePasswordStatus.failure,
            message:
                'Phiên đăng nhập đã thay đổi. Vui lòng mở lại màn hình đổi mật khẩu.',
          ),
        );
      }
    }
  }

  Future<void> _logout() async {
    try {
      await TokenStorage.deleteToken();
    } catch (_) {
      // TokenStorage removes credentials even if an optional cleanup fails.
      if (await TokenStorage.getToken() != null) rethrow;
    }
  }
}
