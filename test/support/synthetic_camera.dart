// Synthetic CameraImage builders for tests.
//
// `Plane`/`CameraImage` in the camera plugin have no public constructors,
// so tests build the platform-interface data types and convert with
// `CameraImage.fromPlatformInterface` - the same conversion the plugin
// performs on a real frame.
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';

/// A yuv420 image whose Y plane is [bytes] with the given row stride
/// (defaults to [width], i.e. no padding).
CameraImage syntheticYuv420({
  required Uint8List bytes,
  required int width,
  required int height,
  int? bytesPerRow,
  int bytesPerPixel = 1,
}) {
  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
      planes: <CameraImagePlane>[
        CameraImagePlane(
          bytes: bytes,
          bytesPerRow: bytesPerRow ?? width,
          bytesPerPixel: bytesPerPixel,
        ),
      ],
      width: width,
      height: height,
    ),
  );
}

/// A bgra8888 image (single non-planar plane, B,G,R,A per pixel).
CameraImage syntheticBgra8888({
  required Uint8List bytes,
  required int width,
  required int height,
  int? bytesPerRow,
}) {
  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(ImageFormatGroup.bgra8888, raw: 1111970369),
      planes: <CameraImagePlane>[
        CameraImagePlane(bytes: bytes, bytesPerRow: bytesPerRow ?? width * 4),
      ],
      width: width,
      height: height,
    ),
  );
}

/// Any other format group (for the unsupported-format paths). [raw] is
/// the platform format constant; the extractor must refuse by group.
CameraImage syntheticImage({
  required ImageFormatGroup group,
  required int raw,
  required Uint8List bytes,
  required int width,
  required int height,
}) {
  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(group, raw: raw),
      planes: <CameraImagePlane>[
        CameraImagePlane(bytes: bytes, bytesPerRow: width),
      ],
      width: width,
      height: height,
    ),
  );
}
