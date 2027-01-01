import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:just_editor_core/just_editor_core.dart' show PreviewGrid3D;
import 'package:just_game_engine/just_game_engine_3d.dart';

/// The lines that show where an emitter's particles start: its shape —
/// a ball, a cone, a box, a ring — placed and turned as it is in the
/// effect, and the effect's forward, in the world (engine axes).
abstract final class ParticleShapeLines {
  /// Segments round a circle.
  static const int segments = 40;

  /// [shape]'s lines, the effect turned by [turn], as runs of six numbers
  /// (x0, y0, z0, x1, y1, z1). A cone's sides and the forward arrow are
  /// [reach] metres long.
  static Float64List of(
    ParticleShapeSpec shape, {
    Quaternion? turn,
    double reach = 0.5,
  }) {
    final out = <double>[];
    final own = Quaternion.identity();
    final (rx, ry, rz) = shape.rotation;
    if (rx != 0 || ry != 0 || rz != 0) {
      own.setEuler(rx * math.pi / 180, ry * math.pi / 180, rz * math.pi / 180);
    }
    final (ox, oy, oz) = shape.offset;
    final v = Vector3.zero();
    // A point of the shape (its own space) to the world.
    void put(double x, double y, double z) {
      v.setValues(x, y, z);
      own.rotate(v);
      v.setValues(v.x + ox, v.y + oy, v.z + oz);
      turn?.rotate(v);
      out
        ..add(v.x)
        ..add(v.y)
        ..add(v.z);
    }

    void line(
      double x0,
      double y0,
      double z0,
      double x1,
      double y1,
      double z1,
    ) {
      put(x0, y0, z0);
      put(x1, y1, z1);
    }

    // A circle of [r] at [z] across forward, [arc] radians of it; or in
    // the plane through forward at [plane] radians round it.
    void circle(double r, {double z = 0, double arc = 2 * math.pi}) {
      final n = math.max(4, (segments * arc / (2 * math.pi)).ceil());
      for (var i = 0; i < n; i++) {
        final a0 = arc * i / n, a1 = arc * (i + 1) / n;
        line(
          math.cos(a0) * r,
          math.sin(a0) * r,
          z,
          math.cos(a1) * r,
          math.sin(a1) * r,
          z,
        );
      }
    }

    void meridian(double r, double plane, {bool half = false}) {
      final from = half ? 0.0 : -math.pi / 2;
      const to = math.pi / 2;
      final n = half ? segments ~/ 4 : segments ~/ 2;
      final c = math.cos(plane), s = math.sin(plane);
      for (var i = 0; i < n; i++) {
        // From the forward pole round to the side and on.
        final a0 = from + (to - from) * i / n;
        final a1 = from + (to - from) * (i + 1) / n;
        line(
          math.cos(a0) * r * c,
          math.cos(a0) * r * s,
          math.sin(a0) * r,
          math.cos(a1) * r * c,
          math.cos(a1) * r * s,
          math.sin(a1) * r,
        );
        if (!half) {
          line(
            -math.cos(a0) * r * c,
            -math.cos(a0) * r * s,
            math.sin(a0) * r,
            -math.cos(a1) * r * c,
            -math.cos(a1) * r * s,
            math.sin(a1) * r,
          );
        }
      }
    }

    final arc = shape.arc.clamp(0.0, 360.0) * math.pi / 180;
    final r = shape.radius;
    switch (shape.kind) {
      case ParticleShapeKind.point:
        final c = math.max(0.02, reach * 0.06);
        line(-c, 0, 0, c, 0, 0);
        line(0, -c, 0, 0, c, 0);
        line(0, 0, -c, 0, 0, c);
      case ParticleShapeKind.sphere:
        circle(r, arc: arc);
        meridian(r, 0);
        meridian(r, math.pi / 2);
      case ParticleShapeKind.hemisphere:
        circle(r, arc: arc);
        meridian(r, 0, half: true);
        meridian(r, math.pi, half: true);
        meridian(r, math.pi / 2, half: true);
        meridian(r, -math.pi / 2, half: true);
      case ParticleShapeKind.cone:
        // Its sides [reach] long, however wide it opens.
        final spread = shape.angle.clamp(0.0, 90.0) * math.pi / 180;
        final far = r + reach * math.sin(spread);
        final z = reach * math.cos(spread);
        if (r > 1e-6) circle(r, arc: arc);
        circle(far, z: z, arc: arc);
        for (var i = 0; i < 4; i++) {
          final a = arc * i / 4;
          if (i > 0 && a >= arc - 1e-6) break;
          final c = math.cos(a), s = math.sin(a);
          line(c * r, s * r, 0, c * far, s * far, z);
        }
      case ParticleShapeKind.box:
        final (sx, sy, sz) = shape.size;
        final hx = sx / 2, hy = sy / 2, hz = sz / 2;
        for (final y in [-hy, hy]) {
          for (final z in [-hz, hz]) {
            line(-hx, y, z, hx, y, z);
          }
        }
        for (final x in [-hx, hx]) {
          for (final z in [-hz, hz]) {
            line(x, -hy, z, x, hy, z);
          }
        }
        for (final x in [-hx, hx]) {
          for (final y in [-hy, hy]) {
            line(x, y, -hz, x, y, hz);
          }
        }
      case ParticleShapeKind.circle:
        circle(r, arc: arc);
        if (shape.thickness < 1) circle(r * (1 - shape.thickness), arc: arc);
      case ParticleShapeKind.edge:
        final h = shape.length / 2;
        final tick = math.max(0.01, reach * 0.04);
        line(-h, 0, 0, h, 0, 0);
        line(-h, -tick, 0, -h, tick, 0);
        line(h, -tick, 0, h, tick, 0);
    }
    return Float64List.fromList(out);
  }

  /// The effect's forward, an arrow [reach] metres long from its origin,
  /// turned by [turn]: (x0, y0, z0, x1, y1, z1) runs as [of] gives.
  static Float64List forward({Quaternion? turn, double reach = 0.5}) {
    final head = reach * 0.12;
    final points = <Vector3>[
      Vector3(0, 0, 0),
      Vector3(0, 0, reach),
      Vector3(0, 0, reach),
      Vector3(head * 0.6, 0, reach - head),
      Vector3(0, 0, reach),
      Vector3(-head * 0.6, 0, reach - head),
    ];
    final out = Float64List(points.length * 3);
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      turn?.rotate(p);
      out
        ..[i * 3] = p.x
        ..[i * 3 + 1] = p.y
        ..[i * 3 + 2] = p.z;
    }
    return out;
  }
}

/// Draws [ParticleShapeLines] over a preview seen through [projectionView]
/// (projection · view): the shape in [color], the forward arrow blue.
final class ParticleShapePainter extends CustomPainter {
  /// A painter of [shape] and [forward].
  ParticleShapePainter({
    required this.projectionView,
    required this.shape,
    required this.forward,
    required this.color,
  });

  /// What projects the world onto the view.
  final Matrix4? projectionView;

  /// The shape's lines.
  final Float64List shape;

  /// The forward arrow's lines.
  final Float64List forward;

  /// The shape's colour.
  final Color color;

  /// The forward arrow's colour: the Z axis's blue.
  static const Color forwardColor = Color(0xFF6FA8F5);

  @override
  void paint(Canvas canvas, Size size) {
    final m = projectionView;
    if (m == null) return;
    void lines(Float64List l, Paint paint) {
      for (var i = 0; i + 5 < l.length; i += 6) {
        final a = PreviewGrid3D.project(m, size, l[i], l[i + 1], l[i + 2]);
        final b = PreviewGrid3D.project(m, size, l[i + 3], l[i + 4], l[i + 5]);
        if (a == null || b == null) continue;
        canvas.drawLine(a, b, paint);
      }
    }

    lines(
      shape,
      Paint()
        ..color = color
        ..strokeWidth = 1.2
        ..isAntiAlias = true,
    );
    lines(
      forward,
      Paint()
        ..color = forwardColor.withValues(alpha: 0.9)
        ..strokeWidth = 1.4
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(ParticleShapePainter old) =>
      !identical(old.projectionView, projectionView) ||
      !identical(old.shape, shape) ||
      !identical(old.forward, forward) ||
      old.color != color;
}
