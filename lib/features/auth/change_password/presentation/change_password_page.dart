import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/app_router.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../data/auth_repository.dart';
import '../../shared/auth_validation.dart';
import '../bloc/change_password_cubit.dart';

class ChangePasswordPage extends StatelessWidget {
  final AuthRepository? repository;
  const ChangePasswordPage({super.key, this.repository});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => ChangePasswordCubit(repository: repository),
    child: const _ChangePasswordView(),
  );
}

class _ChangePasswordView extends StatefulWidget {
  const _ChangePasswordView();
  @override
  State<_ChangePasswordView> createState() => _ChangePasswordViewState();
}

class _ChangePasswordViewState extends State<_ChangePasswordView> {
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    context.read<ChangePasswordCubit>().submit(
      _current.text,
      _password.text,
      _confirmation.text,
    );
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<ChangePasswordCubit, ChangePasswordState>(
    listener: (context, state) {
      if (state.status == ChangePasswordStatus.success ||
          state.status == ChangePasswordStatus.loginRequired) {
        _current.clear();
        _password.clear();
        _confirmation.clear();
        final messenger = ScaffoldMessenger.of(context);
        context.go(AppRouter.login);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              state.status == ChangePasswordStatus.success
                  ? 'Đổi mật khẩu thành công. Vui lòng đăng nhập lại.'
                  : 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
            ),
          ),
        );
      }
    },
    builder:
        (context, state) => PopScope(
          canPop: !state.loading,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                excluding: state.loading,
                child: AbsorbPointer(
                  absorbing: state.loading,
                  child: Scaffold(
                    appBar: AppBar(
                      title: const Text('Đổi mật khẩu'),
                      automaticallyImplyLeading: !state.loading,
                    ),
                    body: SafeArea(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSizes.pageMargin),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SizedBox(height: AppSizes.spacingM),
                                Icon(
                                  Icons.lock_outline,
                                  size: 48,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(height: AppSizes.spacingM),
                                const AppText(
                                  'Bảo vệ tài khoản của bạn',
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                                const SizedBox(height: AppSizes.spacingS),
                                const AppText(
                                  'Sau khi cập nhật mật khẩu, bạn cần đăng nhập lại.',
                                ),
                                const SizedBox(height: AppSizes.spacingL),
                                AppTextField(
                                  label: 'Mật khẩu hiện tại',
                                  hintText: 'Nhập mật khẩu hiện tại',
                                  controller: _current,
                                  isPassword: true,
                                  adaptiveHeight: true,
                                  enabled: !state.loading,
                                  errorMessage: state.currentPasswordError,
                                  autofillHints: const [AutofillHints.password],
                                  textInputAction: TextInputAction.next,
                                  onChanged:
                                      (_) =>
                                          context
                                              .read<ChangePasswordCubit>()
                                              .clearErrors(),
                                ),
                                const SizedBox(height: AppSizes.spacingM),
                                AppTextField(
                                  label: 'Mật khẩu mới',
                                  hintText: 'Nhập mật khẩu mới',
                                  controller: _password,
                                  isPassword: true,
                                  adaptiveHeight: true,
                                  enabled: !state.loading,
                                  errorMessage: state.newPasswordError,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.next,
                                  onChanged:
                                      (_) =>
                                          context
                                              .read<ChangePasswordCubit>()
                                              .clearErrors(),
                                ),
                                const SizedBox(height: AppSizes.spacingS),
                                AppText(
                                  AuthValidation.passwordRule,
                                  fontSize: 12,
                                  color:
                                      Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: AppSizes.spacingM),
                                AppTextField(
                                  label: 'Xác nhận mật khẩu mới',
                                  hintText: 'Nhập lại mật khẩu mới',
                                  controller: _confirmation,
                                  isPassword: true,
                                  adaptiveHeight: true,
                                  enabled: !state.loading,
                                  errorMessage: state.confirmationError,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _submit(),
                                  onChanged:
                                      (_) =>
                                          context
                                              .read<ChangePasswordCubit>()
                                              .clearErrors(),
                                ),
                                if (state.message != null) ...[
                                  const SizedBox(height: AppSizes.spacingM),
                                  AppText(
                                    state.message!,
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ],
                                const SizedBox(height: AppSizes.spacingL),
                                PrimaryButton(
                                  text: 'Cập nhật mật khẩu',
                                  isLoading: state.loading,
                                  showLoadingAnimation: false,
                                  onPressed: _submit,
                                ),
                                const SizedBox(height: AppSizes.spacingL),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (state.loading) ...[
                Positioned.fill(
                  child: ModalBarrier(
                    key: const ValueKey('change-password-loading-barrier'),
                    dismissible: false,
                    color: Theme.of(
                      context,
                    ).colorScheme.surface.withValues(alpha: 0.82),
                  ),
                ),
                Positioned.fill(
                  child: SafeArea(
                    child: Center(
                      child: Semantics(
                        label: 'Đang cập nhật mật khẩu...',
                        liveRegion: true,
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.all(AppSizes.spacingL),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(height: AppSizes.spacingM),
                                const AppText(
                                  'Đang cập nhật mật khẩu...',
                                  textAlign: TextAlign.center,
                                  fontWeight: FontWeight.w600,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
  );
}
