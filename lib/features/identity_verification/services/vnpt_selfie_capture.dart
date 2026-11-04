import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../models/vnpt_ekyc.dart';

class VnptSelfieCapture {
  final ImagePicker _picker;

  VnptSelfieCapture({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  Future<VnptImage?> capture() async {
    final photo = await _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (photo == null) return null;
    return readPhoto(photo);
  }

  // Shared by the embedded front camera and the existing camera adapter.
  Future<VnptImage> readPhoto(XFile photo) async {
    try {
      if (await photo.length() > VnptImage.maximumBytes) {
        throw const VnptFailure(
          'Ảnh chân dung vượt quá 5 MB. Vui lòng chụp lại.',
        );
      }
      return VnptImage.fromBytes(await photo.readAsBytes());
    } finally {
      // Camera output is a temporary app copy, never a gallery original.
      try {
        await File(photo.path).delete();
      } catch (_) {
        // Cache cleanup must not turn a valid capture into a failed request.
      }
    }
  }
}
