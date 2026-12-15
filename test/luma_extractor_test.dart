// LumaExtractor against synthetic camera buffers: stride indexing,
// Rec. 601 weights, sample steps, and the loud failures.
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/models/luma_frame.dart';
import 'package:frame_guard/vision/luma_extractor.dart';

import 'support/synthetic_camera.dart';

void main() {
  group('yuv420', () {
    test('rows are indexed by stride, not by width', () {
      // Width 4 with a stride of 6: two padding bytes per row carry a
      // sentinel that must never appear in the output.
      final Uint8List bytes = Uint8List.fromList(<int>[
        10, 11, 12, 13, 99, 99, //
        20, 21, 22, 23, 99, 99,
      ]);
      final LumaFrame frame = LumaExtractor.extract(
        syntheticYuv420(bytes: bytes, width: 4, height: 2, bytesPerRow: 6),
      );
      expect(frame.width, 4);
      expect(frame.height, 2);
      expect(frame.pixels, <int>[10, 11, 12, 13, 20, 21, 22, 23]);
    });

    test('step 1 copies every pixel, step 2 every other one', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        for (int y = 0; y < 4; y++)
          for (int x = 0; x < 4; x++) y * 10 + x,
      ]);
      final CameraImage image = syntheticYuv420(
        bytes: bytes,
        width: 4,
        height: 4,
      );

      final LumaFrame step1 = LumaExtractor.extract(image);
      expect(step1.pixels, bytes);

      final LumaFrame step2 = LumaExtractor.extract(image, step: 2);
      expect(step2.width, 2);
      expect(step2.height, 2);
      expect(step2.pixels, <int>[0, 2, 20, 22]);
    });

    test('a plane too short for its stride throws', () {
      // Stride claims 4 bytes/row x 2 rows; only 5 bytes are present.
      final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      expect(
        () => LumaExtractor.extract(
          syntheticYuv420(bytes: bytes, width: 4, height: 2),
        ),
        throwsFormatException,
      );
    });
  });

  group('bgra8888', () {
    test('Rec. 601 integer weights per pixel', () {
      // Pixels in B,G,R,A order: pure blue, pure green, pure red, mixed.
      final Uint8List bytes = Uint8List.fromList(<int>[
        255, 0, 0, 255, //
        0, 255, 0, 255,
        0, 0, 255, 255,
        10, 20, 30, 255,
      ]);
      final LumaFrame frame = LumaExtractor.extract(
        syntheticBgra8888(bytes: bytes, width: 4, height: 1),
      );
      // (29*B + 150*G + 77*R) >> 8 per pixel.
      expect(frame.pixels, <int>[
        (29 * 255) >> 8, // 28
        (150 * 255) >> 8, // 149
        (77 * 255) >> 8, // 76
        (77 * 30 + 150 * 20 + 29 * 10) >> 8, // 21
      ]);
    });

    test('step 2 samples whole pixels, stride-aware', () {
      // Width 4, stride 20 (4 padding bytes): pixels are 4 bytes each.
      final Uint8List bytes = Uint8List.fromList(<int>[
        1,
        2,
        3,
        255,
        2,
        2,
        3,
        255,
        3,
        2,
        3,
        255,
        4,
        2,
        3,
        255,
        9,
        9,
        9,
        9,
        5,
        2,
        3,
        255,
        6,
        2,
        3,
        255,
        7,
        2,
        3,
        255,
        8,
        2,
        3,
        255,
        9,
        9,
        9,
        9,
      ]);
      final LumaFrame frame = LumaExtractor.extract(
        syntheticBgra8888(bytes: bytes, width: 4, height: 2, bytesPerRow: 20),
        step: 2,
      );
      expect(frame.width, 2);
      expect(frame.height, 1);
      expect(frame.pixels, <int>[
        (77 * 3 + 150 * 2 + 29 * 1) >> 8,
        (77 * 3 + 150 * 2 + 29 * 3) >> 8,
      ]);
    });

    test('a plane too short for its stride throws', () {
      final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3, 255]);
      expect(
        () => LumaExtractor.extract(
          syntheticBgra8888(bytes: bytes, width: 2, height: 2),
        ),
        throwsFormatException,
      );
    });
  });

  group('unsupported input', () {
    test('an unsupported format group throws', () {
      expect(
        () => LumaExtractor.extract(
          syntheticImage(
            group: ImageFormatGroup.nv21,
            raw: 17,
            bytes: Uint8List(16),
            width: 4,
            height: 4,
          ),
        ),
        throwsFormatException,
      );
    });

    test('a sample step below 1 throws', () {
      expect(
        () => LumaExtractor.extract(
          syntheticYuv420(bytes: Uint8List(16), width: 4, height: 4),
          step: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
