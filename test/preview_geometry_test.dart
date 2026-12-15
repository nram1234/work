// The measured-frame rectangle: one computation shared by the preview
// layout and the framing guide. Pure Dart over Size2D/Rect2D - the stream
// size is sensor-oriented (landscape 1280x720 in a portrait app), which
// the `portrait` swap has to undo.
import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/vision/preview_geometry.dart';

void main() {
  group('measuredFrameRect', () {
    test('portrait phone, 16:9 stream, contain centres it with bars', () {
      final Rect2D rect = measuredFrameRect(
        streamSize: const Size2D(1280, 720),
        screenSize: const Size2D(1080, 2400),
        fit: PreviewFit.contain,
      );
      // Displayed stream is 720x1280 (portrait swap); scale 1.5 fits the
      // width exactly and leaves (2400-1920)/2 = 240 bars top/bottom.
      expect(rect.left, closeTo(0, 0.001));
      expect(rect.top, closeTo(240, 0.001));
      expect(rect.width, closeTo(1080, 0.001));
      expect(rect.height, closeTo(1920, 0.001));
    });

    test('landscape screen, landscape stream, contain centres sideways', () {
      final Rect2D rect = measuredFrameRect(
        streamSize: const Size2D(1280, 720),
        screenSize: const Size2D(2400, 1080),
        fit: PreviewFit.contain,
        portrait: false,
      );
      expect(rect.left, closeTo(240, 0.001));
      expect(rect.top, closeTo(0, 0.001));
      expect(rect.width, closeTo(1920, 0.001));
      expect(rect.height, closeTo(1080, 0.001));
    });

    test('a 4:3 stream is wider than a 16:9 preview box in portrait', () {
      // The defect this fixes: the marks used to describe the screen (or
      // the 16:9 preview), while the measured frame was 4:3. In a 9:16
      // window the 4:3 portrait stream covers the full width and only
      // 4/3 of the width in height, centred.
      final Rect2D rect = measuredFrameRect(
        streamSize: const Size2D(1280, 960),
        screenSize: const Size2D(1080, 1920),
        fit: PreviewFit.contain,
      );
      expect(rect.width, closeTo(1080, 0.001));
      expect(rect.height, closeTo(1440, 0.001));
      expect(rect.top, closeTo(240, 0.001));
    });

    test('cover overflows a narrower screen instead of shrinking', () {
      final Rect2D rect = measuredFrameRect(
        streamSize: const Size2D(1280, 720),
        screenSize: const Size2D(800, 600),
        fit: PreviewFit.cover,
        portrait: false,
      );
      // Scale is height-driven (600/720); the fitted width (1066.7) is
      // wider than the 800px screen and centred, hence negative left.
      expect(rect.height, closeTo(600, 0.001));
      expect(rect.width, closeTo(1280 * 600 / 720, 0.001));
      expect(rect.width, greaterThan(800));
      expect(rect.left, lessThan(0));
      expect(rect.right, greaterThan(800));
    });

    test('degenerate sizes return an empty rect, never a throw', () {
      expect(
        measuredFrameRect(
          streamSize: const Size2D(0, 0),
          screenSize: const Size2D(1080, 2400),
          fit: PreviewFit.contain,
        ).isEmpty,
        isTrue,
      );
      expect(
        measuredFrameRect(
          streamSize: const Size2D(1280, 720),
          screenSize: const Size2D(0, 2400),
          fit: PreviewFit.cover,
        ).isEmpty,
        isTrue,
      );
    });
  });
}
