// CameraStartGuard: the re-entry logic behind _startCamera, tested
// without a device. The widget-level behaviour (a controller arriving
// after disposal gets disposed) needs a real CameraController and is
// covered by inspection + the guard contract here.
import 'package:flutter_test/flutter_test.dart';

import 'package:frame_guard/services/camera_start_guard.dart';

void main() {
  group('CameraStartGuard', () {
    test('a second begin while one is in flight is refused', () {
      final CameraStartGuard guard = CameraStartGuard();
      final int? first = guard.begin();
      expect(first, isNotNull);
      expect(guard.isStarting, isTrue);
      expect(guard.begin(), isNull);
    });

    test('finish releases the guard for the next start', () {
      final CameraStartGuard guard = CameraStartGuard();
      final int first = guard.begin()!;
      guard.finish(first);
      expect(guard.isStarting, isFalse);
      final int? second = guard.begin();
      expect(second, isNotNull);
      expect(second, isNot(first));
    });

    test('invalidate supersedes the in-flight token', () {
      final CameraStartGuard guard = CameraStartGuard();
      final int first = guard.begin()!;
      expect(guard.isCurrent(first), isTrue);

      guard.invalidate();
      expect(guard.isCurrent(first), isFalse);
      expect(guard.isStarting, isFalse);

      // A fresh start is allowed immediately and gets a new token.
      final int second = guard.begin()!;
      expect(guard.isCurrent(second), isTrue);
      expect(guard.isCurrent(first), isFalse);
    });

    test('finishing a stale token does not clear a newer start', () {
      final CameraStartGuard guard = CameraStartGuard();
      final int first = guard.begin()!;
      guard.invalidate();
      final int second = guard.begin()!;

      guard.finish(first); // stale: must be a no-op
      expect(guard.isStarting, isTrue);
      expect(guard.isCurrent(second), isTrue);
      expect(guard.begin(), isNull);
    });
  });
}
