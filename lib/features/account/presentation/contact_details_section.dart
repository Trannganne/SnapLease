import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../core/widgets/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../domain/entities/customer_profile.dart';
import '../../auth/data/auth_repository.dart';
import 'bloc/contact_details_cubit.dart';

class ContactDetailsSection extends StatefulWidget {
  final CustomerProfile profile;
  final AuthRepository? repository;
  const ContactDetailsSection({
    super.key,
    required this.profile,
    this.repository,
  });

  @override
  State<ContactDetailsSection> createState() => _ContactDetailsSectionState();
}

class _ContactDetailsSectionState extends State<ContactDetailsSection> {
  late final _cubit = ContactDetailsCubit(
    widget.profile,
    repository: widget.repository,
  );
  late final _email = TextEditingController(text: _cubit.state.email);
  late final _phone = TextEditingController(text: _cubit.state.phone);

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    _cubit.close();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<ContactDetailsCubit, ContactDetailsState>(
    bloc: _cubit,
    listener: (context, state) {
      if (!state.editing) {
        _email.text = state.email;
        _phone.text = state.phone;
      }
      if (state.successMessage != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(state.successMessage!)));
      }
      if (state.loginRequired) context.go(AppRouter.login);
    },
    builder:
        (context, state) => PopScope(
          canPop: !state.saving,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: AppText(
                        'Thông tin liên hệ',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!state.editing)
                      TextButton.icon(
                        onPressed: state.saving ? null : _cubit.startEditing,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Chỉnh sửa'),
                      ),
                  ],
                ),
                if (state.editing) ...[
                  AppTextField(
                    key: const ValueKey('contact-email'),
                    label: 'Email',
                    hintText: 'Nhập email',
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    enabled: !state.saving,
                    adaptiveHeight: true,
                    errorMessage: state.emailError,
                    onChanged: (value) => _cubit.edit(email: value),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    key: const ValueKey('contact-phone'),
                    label: 'Số điện thoại',
                    hintText: 'Nhập số điện thoại',
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.done,
                    enabled: !state.saving,
                    adaptiveHeight: true,
                    errorMessage: state.phoneError,
                    onChanged: (value) => _cubit.edit(phone: value),
                    onSubmitted: (_) => _cubit.save(),
                  ),
                ] else ...[
                  AppText(
                    state.email.isEmpty ? 'Chưa cập nhật email' : state.email,
                  ),
                  const SizedBox(height: 8),
                  AppText(
                    state.phone.isEmpty
                        ? 'Chưa cập nhật số điện thoại'
                        : state.phone,
                  ),
                ],
                const SizedBox(height: 8),
                AppText(
                  state.emailVerified
                      ? (state.editing
                          ? 'Email hiện tại đã xác minh'
                          : 'Email đã xác minh')
                      : (state.editing
                          ? 'Email hiện tại chưa xác minh'
                          : 'Email chưa xác minh'),
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                if (state.editing) ...[
                  const SizedBox(height: 8),
                  const AppText(
                    'Đổi email sẽ yêu cầu đăng nhập lại và xác minh email mới.',
                    fontSize: 12,
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: AppText(
                        state.error!,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    text: 'Lưu thông tin liên hệ',
                    isLoading: state.saving,
                    onPressed: _cubit.hasChanges ? _cubit.save : null,
                  ),
                  TextButton(
                    onPressed: state.saving ? null : _cubit.cancel,
                    child: const Text('Hủy'),
                  ),
                ],
              ],
            ),
          ),
        ),
  );
}
