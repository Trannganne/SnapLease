import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../../domain/entities/customer_profile.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../auth/shared/auth_validation.dart';

class ContactDetailsState {
  final String email, phone;
  final bool emailVerified, editing, saving, loginRequired;
  final String? emailError, phoneError, error, successMessage;
  const ContactDetailsState({
    required this.email,
    required this.phone,
    required this.emailVerified,
    this.editing = false,
    this.saving = false,
    this.loginRequired = false,
    this.emailError,
    this.phoneError,
    this.error,
    this.successMessage,
  });

  ContactDetailsState copyWith({
    String? email,
    String? phone,
    bool? emailVerified,
    bool? editing,
    bool? saving,
    bool? loginRequired,
    String? emailError,
    String? phoneError,
    String? error,
    String? successMessage,
  }) => ContactDetailsState(
    email: email ?? this.email,
    phone: phone ?? this.phone,
    emailVerified: emailVerified ?? this.emailVerified,
    editing: editing ?? this.editing,
    saving: saving ?? this.saving,
    loginRequired: loginRequired ?? this.loginRequired,
    emailError: emailError,
    phoneError: phoneError,
    error: error,
    successMessage: successMessage,
  );
}

class ContactDetailsCubit extends Cubit<ContactDetailsState> {
  final AuthRepository _repository;
  final int _generation = TokenStorage.generation;
  String _savedEmail, _savedPhone;
  bool _running = false;

  ContactDetailsCubit(CustomerProfile profile, {AuthRepository? repository})
    : _repository = repository ?? AuthRepository(),
      _savedEmail = profile.email ?? '',
      _savedPhone = profile.soDienThoai,
      super(
        ContactDetailsState(
          email: profile.email ?? '',
          phone: profile.soDienThoai,
          emailVerified: profile.emailDaXacMinh,
        ),
      );

  bool get hasChanges =>
      state.email.trim().toUpperCase() != _savedEmail.trim().toUpperCase() ||
      state.phone.trim() != _savedPhone.trim();

  bool get _current =>
      _generation == TokenStorage.generation && !TokenStorage.isChanging;

  void startEditing() {
    if (!_running && !isClosed && _current) {
      emit(state.copyWith(editing: true));
    }
  }

  void edit({String? email, String? phone}) {
    if (!_running && !isClosed && state.editing && _current) {
      emit(state.copyWith(email: email, phone: phone));
    }
  }

  void cancel() {
    if (!_running && !isClosed && _current) {
      emit(
        state.copyWith(email: _savedEmail, phone: _savedPhone, editing: false),
      );
    }
  }

  Future<void> save() async {
    if (_running || isClosed || !state.editing || !_current || !hasChanges) {
      return;
    }
    final emailError =
        state.email.trim().isEmpty
            ? 'Vui lòng nhập email.'
            : AuthValidation.emailError(state.email);
    final phoneError =
        RegExp(r'^[0-9]{9,15}$').hasMatch(state.phone.trim())
            ? null
            : 'Số điện thoại phải gồm 9–15 chữ số.';
    if (emailError != null || phoneError != null) {
      emit(state.copyWith(emailError: emailError, phoneError: phoneError));
      return;
    }
    _running = true;
    emit(state.copyWith(saving: true));
    try {
      final token = await TokenStorage.getToken();
      if (!_current || isClosed) return;
      if (token == null || token.isEmpty) {
        emit(state.copyWith(saving: false, loginRequired: true));
        return;
      }
      final result = await _repository.updateContact(
        email: state.email.trim(),
        soDienThoai: state.phone.trim(),
        sessionToken: token,
      );
      // A late response must never clear a newer account's session.
      if (!_current) return;
      _savedEmail = result.email;
      _savedPhone = result.soDienThoai;
      final message =
          result.yeuCauDangNhapLai
              ? 'Cập nhật thông tin liên hệ thành công. Vui lòng đăng nhập lại để xác minh email mới.'
              : 'Cập nhật thông tin liên hệ thành công.';
      if (!isClosed) {
        emit(
          state.copyWith(
            email: result.email,
            phone: result.soDienThoai,
            emailVerified: result.emailDaXacMinh,
            editing: false,
            saving: result.yeuCauDangNhapLai,
            successMessage: message,
          ),
        );
      }
      if (result.yeuCauDangNhapLai) {
        try {
          await TokenStorage.deleteToken();
        } catch (_) {
          // Existing session cleanup removes credentials even if a hook fails.
          if (await TokenStorage.getToken() != null) rethrow;
        }
        if (!isClosed) {
          emit(state.copyWith(saving: false, loginRequired: true));
        }
      }
    } on ContactUpdateFailure catch (failure) {
      if (isClosed || !_current) return;
      String? emailError, phoneError;
      switch (failure.code) {
        case 'EMAIL_ALREADY_USED':
          emailError = 'Email đã được sử dụng bởi tài khoản khác.';
        case 'PHONE_ALREADY_USED':
          phoneError = 'Số điện thoại đã được sử dụng bởi tài khoản khác.';
        case 'CONTACT_ALREADY_USED':
          emailError = phoneError = 'Email hoặc số điện thoại đã được sử dụng.';
        case 'INVALID_CONTACT':
          emailError = 'Vui lòng kiểm tra địa chỉ email.';
          phoneError = 'Vui lòng kiểm tra số điện thoại (9–15 chữ số).';
      }
      emit(
        state.copyWith(
          saving: false,
          emailError: emailError,
          phoneError: phoneError,
          error:
              emailError == null && phoneError == null ? failure.message : null,
        ),
      );
    } catch (_) {
      if (!isClosed && _current) {
        emit(
          state.copyWith(
            saving: false,
            error: 'Không thể cập nhật thông tin liên hệ. Vui lòng thử lại.',
          ),
        );
      }
    } finally {
      _running = false;
    }
  }
}
