import 'package:equatable/equatable.dart';

abstract class LoginEvent extends Equatable {
  const LoginEvent();

  @override
  List<Object?> get props => [];
}

class LoginSubmitted extends LoginEvent {
  final String emailOrPhone;
  final String password;
  final bool rememberMe;

  const LoginSubmitted({
    required this.emailOrPhone,
    required this.password,
    this.rememberMe = false,
  });

  @override
  List<Object?> get props => [emailOrPhone, password, rememberMe];
}

class GoogleLoginSubmitted extends LoginEvent {
  final bool rememberMe;
  const GoogleLoginSubmitted({this.rememberMe = false});

  @override
  List<Object?> get props => [rememberMe];
}

class GooglePhoneSubmitted extends LoginEvent {
  final String phone;
  const GooglePhoneSubmitted(this.phone);

  @override
  List<Object?> get props => [phone];
}

class GoogleLoginCancelled extends LoginEvent {
  const GoogleLoginCancelled();
}
