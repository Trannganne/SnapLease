// Debug entry point for testing capture without authentication or network calls.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/theme/app_theme.dart';
import 'core/widgets/primary_button.dart';
import 'features/identity_verification/models/vnpt_ekyc.dart';
import 'features/identity_verification/presentation/selfie_camera_page.dart';
import 'features/identity_verification/services/vnpt_portrait_sdk.dart';

void main() {
  if (!kDebugMode) return;
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const _CapturePreview()),
      GoRoute(
        path: SelfieCameraPage.routePath,
        builder: (_, _) => const SelfieCameraPage(),
      ),
    ],
  );
  runApp(
    MaterialApp.router(
      title: 'SnapLease',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    ),
  );
}

class _CapturePreview extends StatefulWidget {
  const _CapturePreview();

  @override
  State<_CapturePreview> createState() => _CapturePreviewState();
}

class _CapturePreviewState extends State<_CapturePreview> {
  bool _accepted = false;
  String? _sdkError;
  bool _sdkBusy = false;

  Future<void> _openSdk() async {
    setState(() {
      _sdkBusy = true;
      _sdkError = null;
    });
    try {
      final photo = await VnptPortraitSdk().capture();
      if (mounted) setState(() => _accepted = photo != null);
    } on VnptFailure catch (error) {
      if (mounted) setState(() => _sdkError = error.message);
    } finally {
      if (mounted) setState(() => _sdkBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    final photo = await context.push<VnptImage>(SelfieCameraPage.routePath);
    // Keep no biometric data on this preview screen.
    if (mounted) setState(() => _accepted = photo != null);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('SnapLease · Xem thử camera')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _accepted
                  ? 'Đã chụp và xem lại ảnh. Không gửi ảnh lên máy chủ.'
                  : 'Xem thử camera trước, khung oval và chụp lại. Không gọi API.',
            ),
            const SizedBox(height: 20),
            PrimaryButton(text: 'Mở camera khuôn mặt', onPressed: _open),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _sdkBusy ? null : _openSdk,
              child: const Text('Mở camera VNPT SDK (không gửi ảnh)'),
            ),
            if (_sdkError != null) Text(_sdkError!),
          ],
        ),
      ),
    ),
  );
}
