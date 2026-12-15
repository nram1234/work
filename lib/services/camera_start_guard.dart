/// Re-entry guard for camera startup, extracted from the screen so the
/// logic is testable without a device.
///
/// Camera start is a multi-await sequence (enumerate, build, initialise,
/// lock orientation, start the stream). Lifecycle events can arrive while
/// it is in flight - a `resumed` during a `paused` teardown, a retry tap,
/// a second `resumed` - and without a guard each one builds a second
/// controller, overwrites the first in the screen's field, and leaks it.
///
/// The guard is deliberately tiny and synchronous: [begin] hands out a
/// token to the one start allowed in flight (null for any overlapping
/// start, which the caller ignores), [invalidate] supersedes whatever is
/// in flight (teardown/dispose), and [isCurrent] tells an arriving
/// controller whether its start still owns the screen - if not, the
/// caller disposes it instead of leaking it.
class CameraStartGuard {
  int _generation = 0;
  bool _starting = false;

  /// Whether a start is currently in flight.
  bool get isStarting => _starting;

  /// Begins a start, returning its token, or null if one is already in
  /// flight (the overlapping call is ignored; the in-flight start will
  /// publish its own result).
  int? begin() {
    if (_starting) {
      return null;
    }
    _starting = true;
    return ++_generation;
  }

  /// Whether [token] is still the in-flight start. False after
  /// [invalidate], after a newer [begin], and after [finish].
  bool isCurrent(int token) => _starting && token == _generation;

  /// Ends the in-flight start. A stale token (superseded already) must not
  /// clear a newer start's flag, hence the generation check.
  void finish(int token) {
    if (token == _generation) {
      _starting = false;
    }
  }

  /// Supersedes any in-flight start: its token stops being current, so
  /// when its controller arrives the caller disposes it rather than
  /// publishing it. The next [begin] is allowed immediately.
  void invalidate() {
    _generation++;
    _starting = false;
  }
}
