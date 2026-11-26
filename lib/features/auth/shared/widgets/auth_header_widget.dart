import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_text.dart';

class AuthHeaderWidget extends StatelessWidget {
  final String badgeText;
  final IconData badgeIcon;
  final String title;
  final String subtitle;
  final Color? badgeBgColor;
  final Color? badgeTextColor;
  final bool prominentIcon;
  final bool useLightLogoBackgroundInDarkMode;

  const AuthHeaderWidget({
    super.key,
    required this.badgeText,
    required this.badgeIcon,
    required this.title,
    required this.subtitle,
    this.badgeBgColor,
    this.badgeTextColor,
    this.prominentIcon = false,
    this.useLightLogoBackgroundInDarkMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final logo = Image.asset(
      'assets/images/logo.png',
      height: 48,
      errorBuilder:
          (context, error, stackTrace) => Icon(
            Icons.camera_alt,
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Logo SNAPLEASE
        if (useLightLogoBackgroundInDarkMode &&
            Theme.of(context).brightness == Brightness.dark)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSizes.spacingS,
              vertical: AppSizes.spacingS / 2,
            ),
            decoration: BoxDecoration(
              color: AppColorsLight.surface,
              borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            ),
            child: logo,
          )
        else
          logo,
        const SizedBox(height: 16),
        if (prominentIcon) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .08),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .2),
              ),
            ),
            child: CircleAvatar(
              radius: 28,
              backgroundColor: Theme.of(context).colorScheme.surface,
              child: Icon(
                badgeIcon,
                size: 32,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (!prominentIcon)
          // Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: badgeBgColor ?? const Color(0xFFE8EBFF),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  badgeIcon,
                  size: 14,
                  color:
                      badgeTextColor ?? Theme.of(context).colorScheme.primary,
                ),
                SizedBox(width: 4),
                Flexible(
                  child: AppText(
                    badgeText,
                    color:
                        badgeTextColor ?? Theme.of(context).colorScheme.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 32),
        // Title
        AppText(
          title,
          fontSize: prominentIcon ? 24 : 28,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurface,
          textAlign: TextAlign.center,
        ),
        SizedBox(height: 8),
        // Subtitle
        AppText(
          subtitle,
          fontSize: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
