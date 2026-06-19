import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

/// 프리뷰 스트림 프레임(CameraImage) → JPEG bytes. **무음 캡처**용
/// (takePicture는 한국 iOS에서 셔터음 강제 → 스트림 프레임은 무음).
/// iOS=BGRA8888, Android=YUV420 플랫폼별 변환. 다운스트림(업로드·리빌)은 기존 JPEG 그대로.
Future<Uint8List> cameraFrameToJpeg(CameraImage frame, {int quality = 85}) async {
  final image = Platform.isIOS ? _bgraToImage(frame) : _yuv420ToImage(frame);
  return Uint8List.fromList(img.encodeJpg(image, quality: quality));
}

img.Image _bgraToImage(CameraImage frame) {
  final plane = frame.planes.first;
  return img.Image.fromBytes(
    width: frame.width,
    height: frame.height,
    bytes: plane.bytes.buffer,
    bytesOffset: plane.bytes.offsetInBytes,
    rowStride: plane.bytesPerRow, // 행 패딩 대응
    order: img.ChannelOrder.bgra,
  );
}

img.Image _yuv420ToImage(CameraImage frame) {
  final w = frame.width;
  final h = frame.height;
  final out = img.Image(width: w, height: h);
  final yP = frame.planes[0];
  final uP = frame.planes[1];
  final vP = frame.planes[2];
  final yStride = yP.bytesPerRow;
  final uvRowStride = uP.bytesPerRow;
  final uvPixelStride = uP.bytesPerPixel ?? 1;
  final yb = yP.bytes;
  final ub = uP.bytes;
  final vb = vP.bytes;
  for (var y = 0; y < h; y++) {
    final yRow = y * yStride;
    final uvRow = (y >> 1) * uvRowStride;
    for (var x = 0; x < w; x++) {
      final yf = yb[yRow + x].toDouble();
      final uvIndex = uvRow + (x >> 1) * uvPixelStride;
      final uf = ub[uvIndex] - 128.0;
      final vf = vb[uvIndex] - 128.0;
      // YUV → RGB (BT.601)
      final r = (yf + 1.402 * vf).round().clamp(0, 255);
      final g = (yf - 0.344136 * uf - 0.714136 * vf).round().clamp(0, 255);
      final b = (yf + 1.772 * uf).round().clamp(0, 255);
      out.setPixelRgb(x, y, r, g, b);
    }
  }
  return out;
}
