import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_sizes.dart';
import '../../../core/widgets/app_text.dart';
import '../../../core/widgets/primary_button.dart';

class SupportCenterPage extends StatelessWidget {
  const SupportCenterPage({super.key});

  static const _hotline = '1900123123';
  static const _email = 'snaplease.notifications@gmail.com';

  Future<void> _openContact(
    BuildContext context,
    Uri uri, {
    required String failureMessage,
  }) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Missing apps and platform failures share the same helpful fallback.
    }
    if (opened || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(failureMessage)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final titleGrowth = (MediaQuery.textScalerOf(context).scale(18) - 18).clamp(
      0.0,
      double.infinity,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trung tâm hỗ trợ'),
        toolbarHeight: kToolbarHeight + titleGrowth * 2,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSizes.pageMargin),
          children: [
            Container(
              padding: const EdgeInsets.all(AppSizes.spacingL),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(AppSizes.spacingM),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSizes.spacingS),
                        decoration: BoxDecoration(
                          color: colors.onPrimary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(
                            AppSizes.borderRadius,
                          ),
                        ),
                        child: Icon(
                          Icons.headset_mic_outlined,
                          color: colors.onPrimary,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: AppSizes.spacingS),
                      Expanded(
                        child: AppText(
                          'SnapLease',
                          color: colors.onPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSizes.spacingM),
                  AppText(
                    'SnapLease luôn sẵn sàng hỗ trợ',
                    color: colors.onPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                  const SizedBox(height: AppSizes.spacingS),
                  AppText(
                    'Bạn gặp khó khăn khi đặt thuê, thanh toán hoặc sử dụng '
                    'thiết bị? Hãy liên hệ với chúng tôi để được hỗ trợ.',
                    color: colors.onPrimary.withValues(alpha: 0.9),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSizes.spacingL),
            _contactCard(
              context,
              icon: Icons.phone_outlined,
              title: 'Gọi điện hỗ trợ',
              contact: '1900 123 123',
              contactFontSize: 24,
              description: 'Liên hệ trực tiếp với bộ phận hỗ trợ SnapLease',
              action: 'Gọi ngay',
              onPressed:
                  () => _openContact(
                    context,
                    Uri(scheme: 'tel', path: _hotline),
                    failureMessage:
                        'Không thể mở ứng dụng gọi điện. '
                        'Vui lòng gọi $_hotline từ thiết bị có hỗ trợ gọi điện.',
                  ),
            ),
            const SizedBox(height: AppSizes.spacingM),
            _contactCard(
              context,
              icon: Icons.mail_outline,
              title: 'Gửi email hỗ trợ',
              contact: _email,
              contactFontSize: 16,
              description: 'Gửi mô tả sự cố hoặc yêu cầu cần hỗ trợ',
              action: 'Soạn email',
              onPressed:
                  () => _openContact(
                    context,
                    Uri(
                      scheme: 'mailto',
                      path: _email,
                      query:
                          'subject=${Uri.encodeComponent('Yêu cầu hỗ trợ - SnapLease')}',
                    ),
                    failureMessage:
                        'Không thể mở ứng dụng email. '
                        'Vui lòng cài đặt ứng dụng email hoặc gửi thư đến $_email.',
                  ),
            ),
            const SizedBox(height: AppSizes.spacingL),
            const AppText(
              'Chúng tôi có thể hỗ trợ gì?',
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
            const SizedBox(height: AppSizes.spacingM),
            Card(
              elevation: 0,
              shape: _cardShape(context),
              child: Padding(
                padding: const EdgeInsets.all(AppSizes.spacingM),
                child: Column(
                  children: [
                    for (final (index, topic) in _topics.indexed) ...[
                      if (index > 0)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppSizes.spacingM,
                          ),
                          child: Divider(),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(topic.icon, color: colors.primary),
                          const SizedBox(width: AppSizes.spacingM),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AppText(
                                  topic.title,
                                  fontWeight: FontWeight.w600,
                                ),
                                const SizedBox(height: AppSizes.spacingS / 2),
                                AppText(
                                  topic.description,
                                  color: colors.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSizes.spacingL),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSizes.spacingS),
                Expanded(
                  child: AppText(
                    'Vui lòng mô tả rõ vấn đề khi liên hệ để SnapLease '
                    'có thể hỗ trợ bạn hiệu quả hơn.',
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSizes.spacingL),
          ],
        ),
      ),
    );
  }

  RoundedRectangleBorder _cardShape(BuildContext context) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.spacingM),
        side: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      );

  Widget _contactCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String contact,
    required double contactFontSize,
    required String description,
    required String action,
    required VoidCallback onPressed,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: _cardShape(context),
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.spacingM),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSizes.spacingS),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppSizes.borderRadius),
                  ),
                  child: Icon(icon, color: colors.primary),
                ),
                const SizedBox(width: AppSizes.spacingS),
                Expanded(
                  child: AppText(
                    title,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSizes.spacingM),
            AppText(
              contact,
              color: colors.primary,
              fontSize: contactFontSize,
              fontWeight: FontWeight.w600,
            ),
            const SizedBox(height: AppSizes.spacingS),
            AppText(description, color: colors.onSurfaceVariant),
            const SizedBox(height: AppSizes.spacingM),
            PrimaryButton(
              text: action,
              onPressed: onPressed,
              suffixIcon: const Icon(
                Icons.open_in_new,
                size: 18,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _topics = [
    (
      icon: Icons.shopping_bag_outlined,
      title: 'Đặt thuê và thanh toán',
      description: 'Hướng dẫn đặt thuê, thanh toán và kiểm tra giao dịch.',
    ),
    (
      icon: Icons.camera_alt_outlined,
      title: 'Sự cố trong quá trình sử dụng thiết bị',
      description: 'Hướng dẫn sử dụng và trao đổi về sự cố thiết bị.',
    ),
    (
      icon: Icons.swap_horiz_outlined,
      title: 'Nhận và trả thiết bị',
      description: 'Giải đáp về lịch hẹn, địa điểm và bàn giao thiết bị.',
    ),
    (
      icon: Icons.receipt_long_outlined,
      title: 'Hợp đồng, tiền cọc và quyết toán',
      description: 'Giải đáp thông tin hợp đồng, tiền cọc và các khoản phí.',
    ),
  ];
}
