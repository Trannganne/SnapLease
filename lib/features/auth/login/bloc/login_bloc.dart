import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../../core/network/customer_error_message.dart';
import '../../data/auth_repository.dart';
import '../../data/google_auth_service.dart';
import '../../shared/auth_validation.dart';
import 'login_event.dart';
import 'login_state.dart';

class LoginBloc extends Bloc<LoginEvent, LoginState> {
  final AuthRepository authRepository;
  bool _busy = false;
  bool _googleRememberMe = false;
  int? _googleGeneration;

  LoginBloc({required this.authRepository}) : super(const LoginState()) {
    on<LoginSubmitted>(_onLoginSubmitted);
    on<GoogleLoginSubmitted>(_onGoogleLoginSubmitted);
    on<GooglePhoneSubmitted>(_onGooglePhoneSubmitted);
    on<GoogleLoginCancelled>((event, emit) {
      if (_busy || !state.requiresGooglePhone) return;
      authRepository.cancelGoogleLogin();
      _googleGeneration = null;
      emit(const LoginState());
    });
  }

  Future<void> _saveSession(
    Map<String, dynamic> data, {
    required bool rememberMe,
  }) async {
    final token = data['accessToken'];
    if (token is! String || token.trim().isEmpty) {
      throw Exception('Không thể đăng nhập. Vui lòng thử lại.');
    }
    await TokenStorage.saveToken(
      token,
      accountId: data['maTaiKhoan'] as String?,
      rememberMe: rememberMe,
    );
  }

  Future<void> _onGoogleLoginSubmitted(
    GoogleLoginSubmitted event,
    Emitter<LoginState> emit,
  ) async {
    if (_busy ||
        state.requiresGooglePhone ||
        state.status == LoginStatus.success) {
      return;
    }
    _busy = true;
    _googleRememberMe = event.rememberMe;
    _googleGeneration = TokenStorage.generation;
    emit(const LoginState(status: LoginStatus.loading));
    try {
      final data = await authRepository.startGoogleLogin();
      if (emit.isDone) return;
      if (data == null) {
        emit(const LoginState());
      } else {
        await _completeGoogleLogin(data, emit);
      }
    } catch (error) {
      if (!emit.isDone) _googleFailure(error, emit);
    } finally {
      if (isClosed) authRepository.cancelGoogleLogin();
      _busy = false;
    }
  }

  Future<void> _onGooglePhoneSubmitted(
    GooglePhoneSubmitted event,
    Emitter<LoginState> emit,
  ) async {
    if (_busy || !state.requiresGooglePhone) return;
    final validation = AuthValidation.googlePhoneError(event.phone);
    if (validation != null) {
      emit(LoginState(requiresGooglePhone: true, phoneError: validation));
      return;
    }
    if (_googleGeneration != TokenStorage.generation ||
        TokenStorage.isChanging) {
      authRepository.cancelGoogleLogin();
      emit(const LoginState());
      return;
    }
    _busy = true;
    emit(
      const LoginState(status: LoginStatus.loading, requiresGooglePhone: true),
    );
    try {
      final data = await authRepository.confirmGooglePhone(event.phone.trim());
      if (!emit.isDone) await _completeGoogleLogin(data, emit);
    } catch (error) {
      if (!emit.isDone) _googleFailure(error, emit);
    } finally {
      _busy = false;
    }
  }

  Future<void> _completeGoogleLogin(
    Map<String, dynamic> data,
    Emitter<LoginState> emit,
  ) async {
    if (_googleGeneration != TokenStorage.generation ||
        TokenStorage.isChanging) {
      emit(const LoginState());
      return;
    }
    await _saveSession(data, rememberMe: _googleRememberMe);
    if (!emit.isDone) emit(const LoginState(status: LoginStatus.success));
  }

  void _googleFailure(Object error, Emitter<LoginState> emit) {
    if (_googleGeneration != TokenStorage.generation ||
        TokenStorage.isChanging) {
      authRepository.cancelGoogleLogin();
      emit(const LoginState());
      return;
    }
    final failure =
        error is GoogleLoginFailure ? error : const GoogleLoginFailure();
    if (failure.code == 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP' ||
        (failure.code == 'PHONE_ALREADY_USED' && state.requiresGooglePhone)) {
      emit(
        LoginState(
          requiresGooglePhone: true,
          phoneError:
              failure.code == 'PHONE_ALREADY_USED'
                  ? 'Số điện thoại đã được sử dụng. Vui lòng nhập số khác.'
                  : null,
        ),
      );
    } else {
      authRepository.cancelGoogleLogin();
      emit(
        LoginState(status: LoginStatus.failure, googleError: failure.message),
      );
    }
  }

  @override
  Future<void> close() {
    authRepository.cancelGoogleLogin();
    return super.close();
  }

  Future<void> _onLoginSubmitted(
    LoginSubmitted event,
    Emitter<LoginState> emit,
  ) async {
    if (_busy ||
        state.requiresGooglePhone ||
        state.status == LoginStatus.success) {
      return;
    }
    // 1. Local validation
    String? emailError;
    String? passwordError;

    if (event.emailOrPhone.trim().isEmpty) {
      emailError = 'Vui lòng nhập tên đăng nhập';
    }
    if (event.password.isEmpty) {
      passwordError = 'Vui lòng nhập mật khẩu';
    }

    if (emailError != null || passwordError != null) {
      emit(
        LoginState(
          status: LoginStatus.initial,
          emailOrPhoneError: emailError,
          passwordError: passwordError,
        ),
      );
      return;
    }

    // Clear previous errors and set loading
    _busy = true;
    emit(const LoginState(status: LoginStatus.loading));

    try {
      final responseData = await authRepository.login(
        event.emailOrPhone,
        event.password,
      );

      if (emit.isDone) return;
      await _saveSession(responseData, rememberMe: event.rememberMe);

      if (!emit.isDone) emit(const LoginState(status: LoginStatus.success));
    } catch (e) {
      if (emit.isDone) return;
      final errorMsg = customerErrorMessage(e);

      if (errorMsg.contains('mật khẩu') || errorMsg.contains('tài khoản')) {
        emit(LoginState(status: LoginStatus.failure, passwordError: errorMsg));
      } else if (errorMsg.contains('kết nối')) {
        emit(
          LoginState(status: LoginStatus.failure, emailOrPhoneError: errorMsg),
        );
      } else {
        emit(
          LoginState(status: LoginStatus.failure, emailOrPhoneError: errorMsg),
        );
      }
    } finally {
      _busy = false;
    }
  }
}
