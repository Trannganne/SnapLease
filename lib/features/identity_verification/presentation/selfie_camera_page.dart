import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/app_text.dart';
import '../../../core/widgets/primary_button.dart';
import '../models/vnpt_ekyc.dart';
import '../services/vnpt_selfie_capture.dart';

/// Local capture only. This page never calls an API or decides verification.
class SelfieCameraPage extends StatefulWidget {
  static const routePath = '/identity-verification/selfie';

  final Future<CameraController> Function()? createController;

  const SelfieCameraPage({super.key, this.createController});

  @override
  State<SelfieCameraPage> createState() => _SelfieCameraPageState();
}

class _SelfieCameraPageState extends State<SelfieCameraPage>
    with WidgetsBindingObserver {
  final _capture = VnptSelfieCapture();
  CameraController? _controller;
  Future<void> _release = Future.value();
  VnptImage? _photo;
  String? _error;
  bool _ready = false;
  bool _taking = false;
  bool _active = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_openCamera());
  }

  Future<CameraController> _frontCamera() async {
    final cameras = await availableCameras();
    final front = cameras.where(
      (c) => c.lensDirection == CameraLensDirection.front,
    );
    if (front.isEmpty) {
      throw const VnptFailure('Không tìm thấy camera trước trên thiết bị.');
    }
    return CameraController(
      front.first,
      ResolutionPreset.high,
      enableAudio: false,
    );
  }

  bool _current(int generation) =>
      mounted && _active && generation == _generation;

  Future<void> _openCamera() async {
    if (!mounted || !_active || _photo != null) return;
    final generation = ++_generation;
    setState(() {
      _ready = false;
      _error = null;
    });
    await _releaseCamera();
    if (!_current(generation)) return;
    CameraController? controller;
    try {
      controller = await (widget.createController ?? _frontCamera)();
      if (!_current(generation)) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      await controller.initialize();
      if (!_current(generation)) return;
      // Keep saved pixels upright without changing the app's orientation policy.
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (_current(generation)) setState(() => _ready = true);
    } catch (error) {
      if (!_current(generation)) return;
      await _releaseCamera();
      if (!_current(generation)) return;
      setState(() {
        _error =
            error is VnptFailure
                ? error.message
                : error is CameraException &&
                    (error.code.contains('AccessDenied') ||
                        error.code.contains('AccessRestricted'))
                ? 'Hãy cho phép SnapLease sử dụng Camera trong Cài đặt ứng dụng, rồi thử lại.'
                : 'Không thể mở camera trước. Hãy đóng ứng dụng đang dùng camera rồi thử lại.';
      });
    }
  }

  Future<void> _releaseCamera() {
    final controller = _controller;
    _controller = null;
    _ready = false;
    _release = _release.then((_) async {
      if (controller != null) {
        try {
          await controller.dispose();
        } on CameraException {
          // Releasing an interrupted camera must not expose native error data.
        }
      }
    });
    return _release;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _active = true;
      if (_photo == null && !_taking) unawaited(_openCamera());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _active = false;
      _generation++;
      unawaited(_releaseCamera());
      if (mounted) setState(() {});
    }
  }

  Future<void> _takePhoto() async {
    final controller = _controller;
    if (!_ready || _taking || controller == null) return;
    final generation = _generation;
    setState(() {
      _taking = true;
      _error = null;
    });
    try {
      // Read and delete the temporary file even if the user leaves this page.
      final photo = await _capture.readPhoto(await controller.takePicture());
      if (!_current(generation)) return;
      setState(() => _photo = photo);
      await _releaseCamera();
    } catch (error) {
      if (_current(generation)) {
        setState(() {
          _error =
              error is VnptFailure
                  ? error.message
                  : 'Chưa chụp được ảnh. Vui lòng giữ máy ổn định và thử lại.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _taking = false);
        if (_active && _photo == null && _controller == null) {
          unawaited(_openCamera());
        }
      }
    }
  }

  void _retake() {
    setState(() => _photo = null);
    unawaited(_openCamera());
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _photo = null;
    unawaited(_releaseCamera());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reviewing = _photo != null;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const AppText(
          'Xác minh khuôn mặt',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder:
              (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppText(
                          reviewing
                              ? 'Kiểm tra ảnh chân dung'
                              : 'Đặt khuôn mặt trong khung oval',
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        AppText(
                          reviewing
                              ? 'Đảm bảo ảnh rõ mặt, đủ sáng và mở mắt trước khi tiếp tục.'
                              : 'Nhìn thẳng camera, mở mắt, bỏ khẩu trang và giữ điện thoại ngang tầm mắt.',
                          color: colors.onSurfaceVariant,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: SizedBox(
                            width: math.min(constraints.maxWidth - 24, 390),
                            height: (constraints.maxHeight * .51).clamp(
                              280.0,
                              420.0,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: ColoredBox(
                                color: Colors.black,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (reviewing)
                                      Semantics(
                                        label:
                                            'Ảnh chân dung vừa chụp, chưa gửi xác minh',
                                        child: Image.memory(
                                          _photo!.bytes,
                                          fit: BoxFit.contain,
                                          gaplessPlayback: false,
                                        ),
                                      )
                                    else if (_ready && _controller != null)
                                      _preview(_controller!)
                                    else if (_error == null)
                                      const Center(
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                        ),
                                      ),
                                    if (!reviewing && _error == null)
                                      const IgnorePointer(
                                        child: CustomPaint(
                                          painter: _FaceOvalPainter(),
                                        ),
                                      ),
                                    if (_error != null && !reviewing)
                                      Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(24),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.no_photography_outlined,
                                                color: Colors.white,
                                                size: 40,
                                              ),
                                              const SizedBox(height: 12),
                                              AppText(
                                                _error!,
                                                color: Colors.white,
                                                textAlign: TextAlign.center,
                                              ),
                                              const SizedBox(height: 12),
                                              OutlinedButton(
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Colors.white,
                                                ),
                                                onPressed:
                                                    _taking
                                                        ? null
                                                        : _openCamera,
                                                child: const Text(
                                                  'Thử lại camera',
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              reviewing
                                  ? Icons.photo_outlined
                                  : Icons.light_mode_outlined,
                              size: 18,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: AppText(
                                reviewing
                                    ? 'Ảnh chỉ được gửi sau khi bạn đồng ý'
                                    : 'Đủ sáng · Rõ mặt · Chỉ một người',
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AppText(
                          reviewing
                              ? 'Chưa có kết quả xác minh danh tính.'
                              : 'Khung chỉ hỗ trợ căn chỉnh. Chưa hỗ trợ kiểm tra người thật qua camera.',
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        PrimaryButton(
                          text:
                              reviewing ? 'Dùng ảnh này' : 'Chụp ảnh khuôn mặt',
                          isLoading: _taking,
                          onPressed:
                              reviewing
                                  ? () => context.pop(_photo)
                                  : _ready && !_taking
                                  ? _takePhoto
                                  : null,
                          suffixIcon: Icon(
                            reviewing
                                ? Icons.arrow_forward
                                : Icons.camera_alt_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        if (reviewing)
                          TextButton.icon(
                            onPressed: _taking ? null : _retake,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Chụp lại'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
  }

  Widget _preview(CameraController controller) {
    // CameraPreview already handles sensor rotation and front-camera mirroring.
    // Cover keeps pixels proportional; the full image is sent, never an oval crop.
    return LayoutBuilder(
      builder: (context, constraints) {
        final portrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        final ratio =
            portrait
                ? 1 / controller.value.aspectRatio
                : controller.value.aspectRatio;
        return ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: constraints.maxHeight * ratio,
                height: constraints.maxHeight,
                child: CameraPreview(controller),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FaceOvalPainter extends CustomPainter {
  const _FaceOvalPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.min(size.width * .72, size.height * .61);
    final oval = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: width,
      height: width * 1.35,
    );
    final mask =
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(oval);
    canvas.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: .52));
    canvas.drawOval(
      oval,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_FaceOvalPainter oldDelegate) => false;
}
