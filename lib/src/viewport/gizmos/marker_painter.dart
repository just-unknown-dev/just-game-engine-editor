import 'dart:typed_data';

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// Draws the viewport's markers ([EditorMarker]): an icon at each entity of
/// a kind, selected or not, so it can be found at a glance.
///
/// A city has thousands of lamps. Only the icons on the screen are drawn,
/// each from a text laid out once, and in 3-D only the [most] nearest of a
/// kind, the farther of those smaller and fainter: a wall of icons hid the
/// level behind it. What is selected keeps its icon wherever it is.
@internal
final class MarkerPainter {
  /// How many icons of one kind are drawn at most in a 3-D view, besides
  /// the selection's.
  static const int most = 100;

  /// The radius of an icon's disc, and the size of its glyph, at full size.
  static const double radius = 16, glyph = 20;

  /// The sizes an icon is drawn in, from full (0) to the last before none:
  /// a text is laid out for each, so few of them.
  static const int steps = 6;

  /// How many labels are kept laid out.
  static const int _labelsKept = 256;

  final Paint _paint = Paint()..isAntiAlias = true;
  final Map<(IconData, Color, int), TextPainter> _icons = {};
  final Map<(String, Color), TextPainter> _labels = {};

  // The markers on the screen this time round, side by side.
  final List<Entity> _entities = [];
  final List<Offset> _at = [];
  final List<double> _away = [];
  final Vector3 _eye = Vector3.zero();

  /// How many icons the last [paint] drew.
  int drawn = 0;

  /// Draws [marker] at every one of [entities] that is on the screen of
  /// [size] through [view] and that [isShown] passes. In 3-D at their place
  /// in space; nothing for one behind the viewer.
  void paint(
    Canvas canvas,
    EditorMarker marker,
    Iterable<Entity> entities,
    EditorView view,
    Size size, {
    required bool Function(Entity entity) isShown,
    required bool Function(Entity entity) isSelected,
  }) {
    drawn = 0;
    if (size.isEmpty) return;
    view.viewportSize = size;
    final flat = view.isPlanar;
    if (!flat) {
      _eye.setFrom(view is OrbitFlyEditorView ? view.eye : view.focus);
    }
    final projector = ScreenProjector(view);
    final screen = (Offset.zero & size).inflate(radius);
    final where = marker.where;
    for (final entity in entities) {
      final position = entity.getComponent<TransformComponent>()?.position;
      if (position == null) continue;
      final at = projector.project(position);
      // Asked last: most of a big level is off the screen.
      if (at == null || !screen.contains(at)) continue;
      if (!isShown(entity) || (where != null && !where(entity))) continue;
      _entities.add(entity);
      _at.add(at);
      if (!flat) _away.add(position.distanceToSquared(_eye));
    }
    if (flat) {
      for (var i = 0; i < _entities.length; i++) {
        _draw(canvas, marker, i, 0);
      }
    } else {
      _drawNearest(canvas, marker, isSelected);
    }
    _entities.clear();
    _at.clear();
    _away.clear();
  }

  /// The [most] nearest, the farthest first so that the near ones lie over
  /// them. With more than that on the screen, they shrink and fade from
  /// half as far as the last of them, so none comes or goes with a jump.
  void _drawNearest(
    Canvas canvas,
    EditorMarker marker,
    bool Function(Entity entity) isSelected,
  ) {
    final n = _entities.length;
    var limit = double.infinity;
    if (n > most) {
      limit = (Float64List.fromList(_away)..sort())[most];
    }
    final order = [
      for (var i = 0; i < n; i++)
        if (_away[i] < limit || isSelected(_entities[i])) i,
    ]..sort((a, b) => _away[b].compareTo(_away[a]));
    for (final i in order) {
      // Of squares: a quarter of it is half as far.
      final far = limit.isInfinite || isSelected(_entities[i])
          ? 0.0
          : ((_away[i] / limit - 0.25) / 0.75).clamp(0.0, 1.0);
      _draw(canvas, marker, i, (far * steps).floor().clamp(0, steps - 1));
    }
  }

  void _draw(Canvas canvas, EditorMarker marker, int i, int step) {
    drawn++;
    final at = _at[i];
    final away = step / steps;
    final scale = 1 - 0.6 * away;
    final color = marker.color;
    final alpha = 1 - 0.8 * away;
    _paint.color = color.withValues(alpha: 0.18 * alpha);
    canvas.drawCircle(at, radius * scale, _paint);
    final icon = _icons[(marker.icon, color, step)] ??= _text(
      String.fromCharCode(marker.icon.codePoint),
      TextStyle(
        fontSize: glyph * scale,
        fontFamily: marker.icon.fontFamily,
        package: marker.icon.fontPackage,
        color: color.withValues(alpha: color.a * alpha),
      ),
    );
    icon.paint(canvas, at - Offset(icon.width / 2, icon.height / 2));
    // A shrunk icon says there is one there; which one, when it is nearer.
    if (step > 0) return;
    final text = marker.label?.call(_entities[i]);
    if (text == null || text.isEmpty) return;
    final label = _label(text, color);
    label.paint(canvas, Offset(at.dx - label.width / 2, at.dy + radius + 2));
  }

  TextPainter _label(String text, Color color) {
    final key = (text, color);
    final kept = _labels.remove(key);
    if (kept != null) return _labels[key] = kept;
    if (_labels.length >= _labelsKept) {
      _labels.remove(_labels.keys.first)!.dispose();
    }
    return _labels[key] = _text(
      text,
      TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color),
    );
  }

  static TextPainter _text(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
}
