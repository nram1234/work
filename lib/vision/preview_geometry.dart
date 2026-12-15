/// Pure rectangle maths tying the measured stream to what is on screen.
///
/// The camera plugin chooses the image-stream size separately from the
/// preview size, and `CameraController` (camera 0.11.4) offers only one
/// `ResolutionPreset` - there is no API to ask for a stream size that
/// matches the preview. So the stream's own dimensions, read from the
/// first `CameraImage`, are the only honest description of the measured
/// area. This file computes that area's rectangle on screen; the preview
/// layout and the framing guide both consume the one result, instead of
/// each describing a different rectangle.
///
/// Deliberately free of Flutter types (`Rect`/`Size` are `dart:ui`): the
/// values cross into widgets as plain doubles, and the maths stays
/// testable (and usable) in pure Dart.
library;

/// A width/height pair in pixels, in whatever orientation the caller
/// supplies (sensor orientation for stream sizes, screen orientation for
/// screen sizes).
class Size2D {
  const Size2D(this.width, this.height);

  final double width;
  final double height;

  bool get isEmpty => width <= 0 || height <= 0;

  @override
  bool operator ==(Object other) =>
      other is Size2D && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'Size2D($width x $height)';
}

/// An axis-aligned rectangle: the screen-space boundary of the measured
/// stream frame. [left]/[top] may be negative under [PreviewFit.cover]
/// (the fitted content is wider/taller than the screen and cropped).
class Rect2D {
  const Rect2D({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
  bool get isEmpty => width <= 0 || height <= 0;

  @override
  bool operator ==(Object other) =>
      other is Rect2D &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'Rect2D($left, $top, $width x $height)';
}

/// How content is fitted into the screen, mirroring BoxFit semantics:
/// [contain] keeps the whole content visible (centred, bars on the long
/// axis); [cover] fills the screen and crops the overflow.
enum PreviewFit { contain, cover }

/// The rectangle of [screenSize] that a stream of [streamSize] covers
/// when fitted with [fit].
///
/// Stream sizes arrive in sensor orientation (typically landscape even in
/// a portrait-locked app, because the sensor is landscape and the plugin
/// rotates for display, not for the delivered buffers). With
/// [portrait] true the stream size is therefore swapped before fitting -
/// that swap is the whole reason the measured 4:3/16:9 frame can be wider
/// than the preview box the user was filling.
///
/// Degenerate inputs (any zero/negative dimension) return an empty rect
/// at the origin rather than dividing by zero; callers treat "empty" as
/// "unknown yet" and draw no guide marks.
Rect2D measuredFrameRect({
  required Size2D streamSize,
  required Size2D screenSize,
  required PreviewFit fit,
  bool portrait = true,
}) {
  if (streamSize.isEmpty || screenSize.isEmpty) {
    return const Rect2D(left: 0, top: 0, width: 0, height: 0);
  }
  final double contentWidth = portrait ? streamSize.height : streamSize.width;
  final double contentHeight = portrait ? streamSize.width : streamSize.height;
  final double scaleX = screenSize.width / contentWidth;
  final double scaleY = screenSize.height / contentHeight;
  final double scale = switch (fit) {
    PreviewFit.contain => scaleX < scaleY ? scaleX : scaleY,
    PreviewFit.cover => scaleX > scaleY ? scaleX : scaleY,
  };
  final double width = contentWidth * scale;
  final double height = contentHeight * scale;
  return Rect2D(
    left: (screenSize.width - width) / 2,
    top: (screenSize.height - height) / 2,
    width: width,
    height: height,
  );
}
