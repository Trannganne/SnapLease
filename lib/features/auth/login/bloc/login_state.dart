import 'package:equatable/equatable.dart';

enum LoginStatus { initial, loading, success, failure }

class LoginState extends Equatable {
  final LoginStatus status;
  final String? emailOrPhoneError;
  final String? passwordError;
  final bool requiresGooglePhone;
  final String? googleError;
  final String? phoneError;

  const LoginState({
    this.status = LoginStatus.initial,
    this.emailOrPhoneError,
    this.passwordError,
    this.requiresGooglePhone = false,
    this.googleError,
    this.phoneError,
  });

  LoginState copyWith({
    LoginStatus? status,
    String? emailOrPhoneError,
    String? passwordError,
    bool clearErrors = false,
    bool? requiresGooglePhone,
    String? googleError,
    String? phoneError,
  }) {
    return LoginState(
      status: status ?? this.status,
      emailOrPhoneError:
          clearErrors ? null : (emailOrPhoneError ?? this.emailOrPhoneError),
      passwordError: clearErrors ? null : (passwordError ?? this.passwordError),
      requiresGooglePhone: requiresGooglePhone ?? this.requiresGooglePhone,
      googleError: clearErrors ? null : (googleError ?? this.googleError),
      phoneError: clearErrors ? null : (phoneError ?? this.phoneError),
    );
  }

  @override
  List<Object?> get props => [
    status,
    emailOrPhoneError,
    passwordError,
    requiresGooglePhone,
    googleError,
    phoneError,
  ];
}
