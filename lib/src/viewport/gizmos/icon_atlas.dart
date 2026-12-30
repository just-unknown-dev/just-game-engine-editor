import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show IconData;

/// The viewport's icons as one picture, so that all of a frame's are drawn
/// in one call: a badge for each kind, dark with a ring and a glyph in its
/// colour, to be read on a white wall and a night sky alike.
///
/// Each badge is there in a few sizes, so a far icon is drawn from one near
/// its own size and stays clean.
@internal
final class IconAtlas {
  /// The radius of a badge at full size, and the size of its glyph, in
  /// pixels of the screen.
  static const double radius = 14, glyph = 17;

  /// The sizes it is drawn in, of full size.
  static const List<double> sizes = [1, 0.7, 0.45];

  /// A line of empty pixels round each badge, so none bleeds into the next.
  static const double _margin = 2;

  ui.Image? _image;
  double _resolution = 0;
  final Map<(IconData, Color), int> _rows = {};
  final Paint _paint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.medium;

  // What the next [flush] draws.
  Float32List _places = Float32List(64 * 4);
  Float32List _sources = Float32List(64 * 4);
  Int32List _tints = Int32List(64);
  final List<(int, int)> _cells = [];
  int _count = 0;

  /// Adds the badge of [icon] in [color] to what [flush] draws, its middle
  /// at [at], [scale] of full size, [alpha] of full strength.
  void add(IconData icon, Color color, Offset at, double scale, double alpha) {
    final row = _rows[(icon, color)] ??= () {
      // A new kind: the picture is made again.
      _drop();
      return _rows.length;
    }();
    var column = sizes.length - 1;
    while (column > 0 && sizes[column] < scale - 0.02) {
      column--;
    }
    if (_count == _tints.length) _grow();
    final i = _count++;
    _cells.add((row, column));
    // Where the middle goes and how far it is shrunk, until [flush] knows
    // the picture's resolution.
    _places
      ..[i * 4] = scale
      ..[i * 4 + 2] = at.dx
      ..[i * 4 + 3] = at.dy;
    _tints[i] = ((alpha.clamp(0.0, 1.0) * 255).round() << 24) | 0xFFFFFF;
  }

  void _grow() {
    final n = _tints.length * 2;
    _places = Float32List(n * 4)..setAll(0, _places);
    _sources = Float32List(n * 4)..setAll(0, _sources);
    _tints = Int32List(n)..setAll(0, _tints);
  }

  /// Draws what was added, in that order, at [resolution] pixels of the
  /// display to one of the screen.
  void flush(Canvas canvas, double resolution) {
    if (_count == 0) return;
    if (resolution != _resolution) _drop();
    final image = _image ??= _make(resolution);
    final cell = _cell;
    for (var i = 0; i < _count; i++) {
      final (row, column) = _cells[i];
      final full = sizes[column];
      final left = _lefts[column] * _resolution, top = row * cell;
      final side = (radius + _margin) * 2 * full * _resolution;
      final shrunk = _places[i * 4] / (full * _resolution);
      _sources
        ..[i * 4] = left
        ..[i * 4 + 1] = top
        ..[i * 4 + 2] = left + side
        ..[i * 4 + 3] = top + side;
      _places
        ..[i * 4] = shrunk
        ..[i * 4 + 1] = 0
        ..[i * 4 + 2] = _places[i * 4 + 2] - side / 2 * shrunk
        ..[i * 4 + 3] = _places[i * 4 + 3] - side / 2 * shrunk;
    }
    canvas.drawRawAtlas(
      image,
      Float32List.sublistView(_places, 0, _count * 4),
      Float32List.sublistView(_sources, 0, _count * 4),
      Int32List.sublistView(_tints, 0, _count),
      BlendMode.modulate,
      null,
      _paint,
    );
    _count = 0;
    _cells.clear();
  }

  /// Where each size's column starts, in pixels of the screen.
  static final List<double> _lefts = () {
    var x = 0.0;
    return [
      for (final size in sizes)
        () {
          final at = x;
          x += (radius + _margin) * 2 * size + 1;
          return at;
        }(),
    ];
  }();

  double get _cell => (radius + _margin) * 2 * _resolution;

  ui.Image _make(double resolution) {
    _resolution = resolution;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final MapEntry(key: (icon, color), value: row) in _rows.entries) {
      for (final (column, size) in sizes.indexed) {
        canvas
          ..save()
          ..translate(_lefts[column] * resolution, row * _cell)
          ..scale(size * resolution);
        _badge(canvas, icon, color);
        canvas.restore();
      }
    }
    final width = _lefts.last + (radius + _margin) * 2 * sizes.last;
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (width * resolution).ceil(),
      (_rows.length * _cell).ceil(),
    );
    picture.dispose();
    return image;
  }

  /// One badge, its square's corner at the origin.
  static void _badge(Canvas canvas, IconData icon, Color color) {
    const middle = Offset(radius + _margin, radius + _margin);
    canvas
      // A dark edge outside the ring: what sets it off from a bright sky.
      ..drawCircle(
        middle,
        radius,
        Paint()..color = const Color(0xFF000000).withValues(alpha: 0.45),
      )
      ..drawCircle(
        middle,
        radius - 1,
        Paint()..color = const Color(0xFF1B1E24).withValues(alpha: 0.88),
      )
      ..drawCircle(
        middle,
        radius - 1.9,
        Paint()
          ..color = color.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    final text = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: glyph,
          height: 1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          // A little towards white: a dark kit's colour is read too.
          color: Color.lerp(color, const Color(0xFFFFFFFF), 0.25),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text
      ..paint(canvas, middle - Offset(text.width / 2, text.height / 2))
      ..dispose();
  }

  void _drop() {
    _image?.dispose();
    _image = null;
  }

  /// Makes the picture again for the next frame: a font has loaded.
  void refresh() => _drop();

  /// Lets go of the picture.
  void dispose() {
    _drop();
    _rows.clear();
    _cells.clear();
    _count = 0;
  }
}
